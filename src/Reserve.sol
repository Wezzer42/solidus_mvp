// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IFlowToken} from "./interfaces/IFlowToken.sol";
import {IPrimeToken} from "./interfaces/IPrimeToken.sol";
import {ProtocolUpgradeable} from "./upgrade/ProtocolUpgradeable.sol";

contract Reserve is ProtocolUpgradeable {
    IFlowToken public flow;
    IPrimeToken public prime;
    address public primeMarket;

    uint256 public maxRedeemActiveRatioBps;
    uint256 public minRedeemActiveRatioBps;
    uint256 public maxReleaseBps;
    /// @dev Deprecated compatibility field. Redemption uses pro-rata × dual signal.
    uint256 public maxClaimPerPrime;

    uint256 public releaseBlock;
    uint256 public releasedInBlock;

    event PrimeRedeemed(address indexed account, uint256 primeBurned, uint256 flowReleased, uint256 activeRatioBps);
    event PrimeMarketSet(address indexed primeMarket);
    event ReserveParametersUpdated(
        uint256 maxRedeemActiveRatioBps, uint256 minRedeemActiveRatioBps, uint256 maxReleaseBps
    );

    error NotPrimeMarket();
    error AlreadyConfigured();
    error ReleaseNotEnabled();
    error SlippageExceeded();
    error NothingToRedeem();
    error ServiceWalletForbidden();
    error InvalidProtocolAddress();
    error InvalidReserveParameters();

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(
        IFlowToken flow_,
        IPrimeToken prime_,
        uint256 maxRedeemActiveRatioBps_,
        uint256 minRedeemActiveRatioBps_,
        uint256 maxReleaseBps_,
        uint256 maxClaimPerPrime_,
        address owner_
    ) external initializer {
        _validateProtocolAddresses(flow_, prime_);
        _validateReserveParameters(maxRedeemActiveRatioBps_, minRedeemActiveRatioBps_, maxReleaseBps_);
        __ProtocolUpgradeable_init(owner_);
        flow = flow_;
        prime = prime_;
        maxRedeemActiveRatioBps = maxRedeemActiveRatioBps_;
        minRedeemActiveRatioBps = minRedeemActiveRatioBps_;
        maxReleaseBps = maxReleaseBps_;
        maxClaimPerPrime = maxClaimPerPrime_;
    }

    function setReserveParameters(
        uint256 maxRedeemActiveRatioBps_,
        uint256 minRedeemActiveRatioBps_,
        uint256 maxReleaseBps_
    ) external onlyOwner whenMutable {
        _validateReserveParameters(maxRedeemActiveRatioBps_, minRedeemActiveRatioBps_, maxReleaseBps_);
        maxRedeemActiveRatioBps = maxRedeemActiveRatioBps_;
        minRedeemActiveRatioBps = minRedeemActiveRatioBps_;
        maxReleaseBps = maxReleaseBps_;
        emit ReserveParametersUpdated(maxRedeemActiveRatioBps_, minRedeemActiveRatioBps_, maxReleaseBps_);
    }

    function setPrimeMarket(address primeMarket_) external onlyOwner whenMutable {
        if (primeMarket != address(0)) revert AlreadyConfigured();
        if (primeMarket_ == address(0) || primeMarket_.code.length == 0) revert InvalidProtocolAddress();
        primeMarket = primeMarket_;
        emit PrimeMarketSet(primeMarket_);
    }

    function _validateProtocolAddresses(IFlowToken flow_, IPrimeToken prime_) internal view {
        if (
            address(flow_) == address(0) || address(prime_) == address(0) || address(flow_) == address(prime_)
                || address(flow_).code.length == 0 || address(prime_).code.length == 0
        ) revert InvalidProtocolAddress();
    }

    function _validateReserveParameters(
        uint256 maxRedeemActiveRatioBps_,
        uint256 minRedeemActiveRatioBps_,
        uint256 maxReleaseBps_
    ) internal pure {
        if (
            maxRedeemActiveRatioBps_ > 10_000 || minRedeemActiveRatioBps_ > 10_000
                || minRedeemActiveRatioBps_ >= maxRedeemActiveRatioBps_ || maxReleaseBps_ == 0 || maxReleaseBps_ > 10_000
        ) revert InvalidReserveParameters();
    }

    function reserveBalance() public view returns (uint256) {
        return flow.balanceOf(address(this));
    }

    function activeRatioBps() public view returns (uint256) {
        uint256 supply = flow.totalSupply();
        if (supply == 0) return 0;
        return (flow.activeSupply() * 10_000) / supply;
    }

    function redemptionSignal(uint256 arBps) public view returns (uint256) {
        uint256 arFactor;
        if (arBps <= minRedeemActiveRatioBps) {
            arFactor = 1e18;
        } else if (arBps < maxRedeemActiveRatioBps) {
            uint256 deficitBps = maxRedeemActiveRatioBps - arBps;
            uint256 rangeBps = maxRedeemActiveRatioBps - minRedeemActiveRatioBps;
            arFactor = (deficitBps * 1e18) / rangeBps;
        }

        uint256 primeCap = prime.cap();
        uint256 primeSupply = prime.totalSupply();
        uint256 scarcityFactor = primeSupply >= primeCap ? 0 : ((primeCap - primeSupply) * 1e18) / primeCap;

        return arFactor > scarcityFactor ? arFactor : scarcityFactor;
    }

    function linearPayoutPerPrime(uint256 arBps) public view returns (uint256) {
        uint256 primeSupply = prime.totalSupply();
        uint256 currentReserve = reserveBalance();
        if (primeSupply == 0 || currentReserve == 0) return 0;

        uint256 proRataPerPrime = (currentReserve * 1e18) / primeSupply;
        return (proRataPerPrime * redemptionSignal(arBps)) / 1e18;
    }

    function quoteRedeemFloor(uint256 primeAmount) public view returns (uint256) {
        uint256 primeSupply = prime.totalSupply();
        uint256 currentReserve = reserveBalance();
        if (primeAmount == 0 || primeSupply == 0 || currentReserve == 0) return 0;

        uint256 proRataClaim = (currentReserve * primeAmount) / primeSupply;
        return (proRataClaim * redemptionSignal(activeRatioBps())) / 1e18;
    }

    function quoteRedeem(uint256 primeAmount) public view returns (uint256) {
        uint256 primeSupply = prime.totalSupply();
        uint256 currentReserve = reserveBalance();
        uint256 rawClaim = quoteRedeemFloor(primeAmount);
        if (rawClaim == 0) return 0;

        uint256 currentAR = activeRatioBps();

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

    function quoteRedeemBurn(uint256 primeAmount) public view returns (uint256 flowReleased, uint256 primeBurned) {
        uint256 floor = quoteRedeemFloor(primeAmount);
        flowReleased = quoteRedeem(primeAmount);
        if (flowReleased == 0 || floor == 0) return (flowReleased, 0);
        if (flowReleased >= floor) return (flowReleased, primeAmount);

        primeBurned = ((primeAmount * flowReleased) + floor - 1) / floor;
    }

    function redeemPrime(uint256 primeAmount) external whenNotPaused returns (uint256 flowReleased) {
        return _redeemPrime(msg.sender, primeAmount, 0);
    }

    function redeemPrime(uint256 primeAmount, uint256 minFlowOut) external whenNotPaused returns (uint256 flowReleased) {
        return _redeemPrime(msg.sender, primeAmount, minFlowOut);
    }

    function redeemPrimeFor(address account, uint256 primeAmount) external whenNotPaused returns (uint256 flowReleased) {
        if (msg.sender != primeMarket) revert NotPrimeMarket();
        return _redeemPrime(account, primeAmount, 0);
    }

    function redeemPrimeFor(address account, uint256 primeAmount, uint256 minFlowOut)
        external
        whenNotPaused
        returns (uint256 flowReleased)
    {
        if (msg.sender != primeMarket) revert NotPrimeMarket();
        return _redeemPrime(account, primeAmount, minFlowOut);
    }

    function _redeemPrime(address account, uint256 primeAmount, uint256 minFlowOut)
        internal
        returns (uint256 flowReleased)
    {
        if (flow.serviceWallets(account)) revert ServiceWalletForbidden();
        if (primeAmount == 0) revert NothingToRedeem();
        uint256 primeBurned;
        (flowReleased, primeBurned) = quoteRedeemBurn(primeAmount);
        if (flowReleased == 0) revert ReleaseNotEnabled();
        if (flowReleased < minFlowOut) revert SlippageExceeded();

        if (block.number != releaseBlock) {
            releaseBlock = block.number;
            releasedInBlock = 0;
        }
        releasedInBlock += flowReleased;
        prime.protocolBurn(account, primeBurned);
        flow.reserveTransfer(account, flowReleased);

        emit PrimeRedeemed(account, primeBurned, flowReleased, activeRatioBps());
    }
}
