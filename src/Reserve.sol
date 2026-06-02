// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IFlowToken} from "./interfaces/IFlowToken.sol";
import {IPrimeToken} from "./interfaces/IPrimeToken.sol";

contract Reserve {
    IFlowToken public immutable flow;
    IPrimeToken public immutable prime;
    address public owner;
    address public pendingOwner;
    address public primeMarket;

    // Redemption is always available.  Per-PRIME payout is the MAX of two linear signals:
    //
    //   AR signal (system stress):
    //     AR >= maxRedeemActiveRatioBps  → 0
    //     AR <= minRedeemActiveRatioBps  → 1
    //     in between                    → linear
    //
    //   Scarcity signal (PRIME rarity vs cap):
    //     primeSupply = 0    → 1   (fully scarce, each PRIME is precious)
    //     primeSupply = cap  → 0   (fully diluted, no scarcity premium)
    //     in between         → linear: (cap - supply) / cap
    //
    //   payout = maxClaimPerPrime × max(AR_factor, scarcity_factor)
    uint256 public immutable maxRedeemActiveRatioBps;
    uint256 public immutable minRedeemActiveRatioBps;
    uint256 public immutable maxReleaseBps;
    uint256 public immutable maxClaimPerPrime;

    uint256 public releaseBlock;
    uint256 public releasedInBlock;

    event PrimeRedeemed(address indexed account, uint256 primeBurned, uint256 flowReleased, uint256 activeRatioBps);
    event PrimeMarketSet(address indexed primeMarket);
    event OwnershipTransferStarted(address indexed currentOwner, address indexed pendingOwner);
    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);

    error NotOwner();
    error NotPendingOwner();
    error NotPrimeMarket();
    error AlreadyConfigured();
    error ReleaseNotEnabled();
    error SlippageExceeded();
    error NothingToRedeem();

    constructor(
        IFlowToken flow_,
        IPrimeToken prime_,
        uint256 maxRedeemActiveRatioBps_,
        uint256 minRedeemActiveRatioBps_,
        uint256 maxReleaseBps_,
        uint256 maxClaimPerPrime_
    ) {
        flow = flow_;
        prime = prime_;
        owner = msg.sender;
        maxRedeemActiveRatioBps = maxRedeemActiveRatioBps_;
        minRedeemActiveRatioBps = minRedeemActiveRatioBps_;
        maxReleaseBps = maxReleaseBps_;
        maxClaimPerPrime = maxClaimPerPrime_;
    }

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    function setPrimeMarket(address primeMarket_) external onlyOwner {
        if (primeMarket != address(0)) revert AlreadyConfigured();
        primeMarket = primeMarket_;
        emit PrimeMarketSet(primeMarket_);
    }

    function transferOwnership(address newOwner) external onlyOwner {
        pendingOwner = newOwner;
        emit OwnershipTransferStarted(owner, newOwner);
    }

    function acceptOwnership() external {
        if (msg.sender != pendingOwner) revert NotPendingOwner();
        address previousOwner = owner;
        owner = msg.sender;
        pendingOwner = address(0);
        emit OwnershipTransferred(previousOwner, msg.sender);
    }

    function reserveBalance() public view returns (uint256) {
        return flow.balanceOf(address(this));
    }

    function activeRatioBps() public view returns (uint256) {
        uint256 supply = flow.totalSupply();
        if (supply == 0) return 0;
        return (flow.activeSupply() * 10_000) / supply;
    }

    /// @notice Per-PRIME payout (in FLOW wei) at the given active-ratio (in bps).
    ///
    ///         Two independent signals are normalised to [0, 1e18]; the higher wins:
    ///
    ///           AR factor      = (maxAR - currentAR) / (maxAR - minAR)   clamped [0,1]
    ///           scarcity factor = (cap - primeSupply) / cap               [0,1]
    ///
    ///         payout = maxClaimPerPrime × max(arFactor, scarcityFactor)
    ///
    ///         This ensures that even at healthy AR, very scarce PRIME retains full
    ///         redemption value — bootstrapping the economy and rewarding last holders.
    function linearPayoutPerPrime(uint256 arBps) public view returns (uint256) {
        // AR factor
        uint256 arFactor;
        if (arBps <= minRedeemActiveRatioBps) {
            arFactor = 1e18;
        } else if (arBps < maxRedeemActiveRatioBps) {
            uint256 deficitBps = maxRedeemActiveRatioBps - arBps;
            uint256 rangeBps = maxRedeemActiveRatioBps - minRedeemActiveRatioBps;
            arFactor = (deficitBps * 1e18) / rangeBps;
        }

        // Scarcity factor: (cap - supply) / cap, linear [0,1]
        uint256 primeCap = prime.cap();
        uint256 primeSupply = prime.totalSupply();
        uint256 scarcityFactor = primeSupply >= primeCap ? 0 : ((primeCap - primeSupply) * 1e18) / primeCap;

        uint256 factor = arFactor > scarcityFactor ? arFactor : scarcityFactor;
        return (maxClaimPerPrime * factor) / 1e18;
    }

    function quoteRedeemFloor(uint256 primeAmount) public view returns (uint256) {
        uint256 primeSupply = prime.totalSupply();
        uint256 currentReserve = reserveBalance();
        if (primeAmount == 0 || primeSupply == 0 || currentReserve == 0) return 0;

        uint256 currentAR = activeRatioBps();
        uint256 perPrimePayout = linearPayoutPerPrime(currentAR);
        if (perPrimePayout == 0) return 0;

        uint256 proRataClaim = (currentReserve * primeAmount) / primeSupply;
        uint256 perPrimeClaim = (primeAmount * perPrimePayout) / 1e18;
        return proRataClaim < perPrimeClaim ? proRataClaim : perPrimeClaim;
    }

    function quoteRedeem(uint256 primeAmount) public view returns (uint256) {
        uint256 primeSupply = prime.totalSupply();
        uint256 currentReserve = reserveBalance();
        uint256 rawClaim = quoteRedeemFloor(primeAmount);
        if (rawClaim == 0) return 0;

        uint256 currentAR = activeRatioBps();

        // Block budget: capped by a per-block rate limit and a driver-based ceiling.
        // Driver = max(AR deficit, PRIME scarcity) so that scarce PRIME can always
        // unlock budget even when AR is healthy.
        uint256 maxReserveRelease = (currentReserve * maxReleaseBps) / 10_000;
        uint256 arDeficitBps = maxRedeemActiveRatioBps > currentAR ? maxRedeemActiveRatioBps - currentAR : 0;
        uint256 primeCap = prime.cap();
        uint256 scarcityBps = primeSupply < primeCap ? ((primeCap - primeSupply) * 10_000) / primeCap : 0;
        uint256 driverBps = arDeficitBps > scarcityBps ? arDeficitBps : scarcityBps;
        uint256 deficitRelease = (flow.totalSupply() * driverBps) / 10_000;
        uint256 budget = maxReserveRelease < deficitRelease ? maxReserveRelease : deficitRelease;

        uint256 alreadyReleased = block.number == releaseBlock ? releasedInBlock : 0;
        if (alreadyReleased >= budget) return 0;
        budget -= alreadyReleased;

        return rawClaim < budget ? rawClaim : budget;
    }

    function redeemPrime(uint256 primeAmount) external returns (uint256 flowReleased) {
        return _redeemPrime(msg.sender, primeAmount, 0);
    }

    function redeemPrime(uint256 primeAmount, uint256 minFlowOut) external returns (uint256 flowReleased) {
        return _redeemPrime(msg.sender, primeAmount, minFlowOut);
    }

    function redeemPrimeFor(address account, uint256 primeAmount) external returns (uint256 flowReleased) {
        if (msg.sender != primeMarket) revert NotPrimeMarket();
        return _redeemPrime(account, primeAmount, 0);
    }

    function redeemPrimeFor(address account, uint256 primeAmount, uint256 minFlowOut)
        external
        returns (uint256 flowReleased)
    {
        if (msg.sender != primeMarket) revert NotPrimeMarket();
        return _redeemPrime(account, primeAmount, minFlowOut);
    }

    function _redeemPrime(address account, uint256 primeAmount, uint256 minFlowOut)
        internal
        returns (uint256 flowReleased)
    {
        if (primeAmount == 0) revert NothingToRedeem();
        flowReleased = quoteRedeem(primeAmount);
        if (flowReleased == 0) revert ReleaseNotEnabled();
        if (flowReleased < minFlowOut) revert SlippageExceeded();

        if (block.number != releaseBlock) {
            releaseBlock = block.number;
            releasedInBlock = 0;
        }
        releasedInBlock += flowReleased;
        prime.protocolBurn(account, primeAmount);
        flow.reserveTransfer(account, flowReleased);

        emit PrimeRedeemed(account, primeAmount, flowReleased, activeRatioBps());
    }
}
