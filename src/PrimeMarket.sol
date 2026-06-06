// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IFlowToken} from "./interfaces/IFlowToken.sol";
import {IPrimeToken} from "./interfaces/IPrimeToken.sol";
import {Reserve} from "./Reserve.sol";
import {ProtocolUpgradeable} from "./upgrade/ProtocolUpgradeable.sol";

contract PrimeMarket is ProtocolUpgradeable {
    IFlowToken public flow;
    IPrimeToken public prime;
    Reserve public reserve;

    uint256 public baseEmissionBps;
    uint256 public circulationRewardBps;
    uint256 public saturationPower;
    uint256 public emissionExcludedSupply;

    struct PrimeSellOrder {
        uint256 primeAmount;
        uint256 flowPrice;
    }

    struct PrimeOrder {
        address seller;
        uint256 primeAmount;
        uint256 flowPrice;
        bool active;
    }

    mapping(address => PrimeSellOrder) public sellOrders;
    uint256 public nextOrderId = 1;
    mapping(uint256 => PrimeOrder) public orders;
    mapping(address => uint256) public activeOrderIdOf;

    event PrimeEmitted(address indexed account, uint256 flowVolume, uint256 primeAmount, uint256 supplyRatioBps);
    event PrimeSellOrderPlaced(uint256 indexed orderId, address indexed seller, uint256 primeAmount, uint256 flowPrice);
    event PrimeSellOrderCancelled(uint256 indexed orderId, address indexed seller);
    event PrimeSettledPeerToPeer(
        uint256 indexed orderId, address indexed buyer, address indexed seller, uint256 primeAmount, uint256 flowPrice
    );
    event PrimeRedeemedThroughMarket(address indexed account, uint256 primeAmount, uint256 flowReleased);
    event MarketParametersUpdated(
        uint256 baseEmissionBps, uint256 circulationRewardBps, uint256 saturationPower, uint256 emissionExcludedSupply
    );

    error OnlyFlow();
    error InvalidOrder();
    error InsufficientPrime();
    error SaturationPowerTooHigh();
    error ReentrantCall();
    error SelfTrade();
    error PriceBelowRedemptionValue();
    error EmissionExcludedSupplyTooHigh();
    error ServiceWalletForbidden();
    error InvalidProtocolAddress();
    error InvalidMarketParameters();
    error FlowTransferFailed();

    bool private locked;
    bool private settlingOrder;

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(
        IFlowToken flow_,
        IPrimeToken prime_,
        Reserve reserve_,
        uint256 baseEmissionBps_,
        uint256 circulationRewardBps_,
        uint256 saturationPower_,
        uint256 emissionExcludedSupply_,
        address owner_
    ) external initializer {
        _validateProtocolAddresses(flow_, prime_, reserve_);
        _validateMarketParameters(prime_, baseEmissionBps_, circulationRewardBps_, saturationPower_, emissionExcludedSupply_);
        __ProtocolUpgradeable_init(owner_);
        flow = flow_;
        prime = prime_;
        reserve = reserve_;
        baseEmissionBps = baseEmissionBps_;
        circulationRewardBps = circulationRewardBps_;
        saturationPower = saturationPower_;
        emissionExcludedSupply = emissionExcludedSupply_;
        nextOrderId = 1;
    }

    function setMarketParameters(
        uint256 baseEmissionBps_,
        uint256 circulationRewardBps_,
        uint256 saturationPower_,
        uint256 emissionExcludedSupply_
    ) external onlyOwner whenMutable {
        _validateMarketParameters(prime, baseEmissionBps_, circulationRewardBps_, saturationPower_, emissionExcludedSupply_);
        baseEmissionBps = baseEmissionBps_;
        circulationRewardBps = circulationRewardBps_;
        saturationPower = saturationPower_;
        emissionExcludedSupply = emissionExcludedSupply_;
        emit MarketParametersUpdated(baseEmissionBps_, circulationRewardBps_, saturationPower_, emissionExcludedSupply_);
    }

    modifier nonReentrant() {
        if (locked) revert ReentrantCall();
        locked = true;
        _;
        locked = false;
    }

    function onFlowTransfer(address from, address, uint256 grossAmount, uint256) external whenNotPaused {
        if (msg.sender != address(flow)) revert OnlyFlow();
        if (settlingOrder) return;
        uint256 rewardVolume = (grossAmount * circulationRewardBps) / 10_000;
        uint256 minted = _emitPrime(from, rewardVolume);
        if (minted > 0) {
            emit PrimeEmitted(from, rewardVolume, minted, emissionSupplyRatioBps());
        }
    }

    function placePrimeSellOrder(uint256 primeAmount, uint256 flowPrice) external whenNotPaused {
        if (flow.serviceWallets(msg.sender)) revert ServiceWalletForbidden();
        if (primeAmount == 0 || flowPrice == 0) revert InvalidOrder();
        if (prime.balanceOf(msg.sender) < primeAmount) revert InsufficientPrime();
        if (flowPrice < reserve.quoteRedeemFloor(primeAmount)) revert PriceBelowRedemptionValue();

        uint256 previousOrderId = activeOrderIdOf[msg.sender];
        if (previousOrderId != 0) {
            orders[previousOrderId].active = false;
            emit PrimeSellOrderCancelled(previousOrderId, msg.sender);
        }

        uint256 orderId = nextOrderId++;
        sellOrders[msg.sender] = PrimeSellOrder({primeAmount: primeAmount, flowPrice: flowPrice});
        activeOrderIdOf[msg.sender] = orderId;
        orders[orderId] = PrimeOrder({seller: msg.sender, primeAmount: primeAmount, flowPrice: flowPrice, active: true});

        emit PrimeSellOrderPlaced(orderId, msg.sender, primeAmount, flowPrice);
    }

    function cancelPrimeSellOrder() external {
        uint256 orderId = activeOrderIdOf[msg.sender];
        if (orderId != 0) {
            orders[orderId].active = false;
            delete activeOrderIdOf[msg.sender];
        }
        delete sellOrders[msg.sender];
        emit PrimeSellOrderCancelled(orderId, msg.sender);
    }

    function buyPrimeFromUser(address seller) external nonReentrant whenNotPaused {
        if (flow.serviceWallets(msg.sender) || flow.serviceWallets(seller)) revert ServiceWalletForbidden();
        if (seller == msg.sender) revert SelfTrade();
        PrimeSellOrder memory order = sellOrders[seller];
        if (order.primeAmount == 0 || order.flowPrice == 0) revert InvalidOrder();
        if (prime.balanceOf(seller) < order.primeAmount) revert InsufficientPrime();
        if (order.flowPrice < reserve.quoteRedeemFloor(order.primeAmount)) revert PriceBelowRedemptionValue();

        uint256 orderId = activeOrderIdOf[seller];
        delete sellOrders[seller];
        delete activeOrderIdOf[seller];
        if (orderId != 0) {
            orders[orderId].active = false;
        }

        prime.protocolBurn(seller, order.primeAmount);
        settlingOrder = true;
        if (!flow.transferFrom(msg.sender, seller, order.flowPrice)) revert FlowTransferFailed();
        settlingOrder = false;
        prime.protocolMint(msg.sender, order.primeAmount);

        emit PrimeSettledPeerToPeer(orderId, msg.sender, seller, order.primeAmount, order.flowPrice);
    }

    function redeemPrime(uint256 primeAmount) external whenNotPaused returns (uint256 flowReleased) {
        if (flow.serviceWallets(msg.sender)) revert ServiceWalletForbidden();
        uint256 primeBefore = prime.balanceOf(msg.sender);
        flowReleased = reserve.redeemPrimeFor(msg.sender, primeAmount);
        emit PrimeRedeemedThroughMarket(msg.sender, primeBefore - prime.balanceOf(msg.sender), flowReleased);
    }

    function redeemPrime(uint256 primeAmount, uint256 minFlowOut) external whenNotPaused returns (uint256 flowReleased) {
        if (flow.serviceWallets(msg.sender)) revert ServiceWalletForbidden();
        uint256 primeBefore = prime.balanceOf(msg.sender);
        flowReleased = reserve.redeemPrimeFor(msg.sender, primeAmount, minFlowOut);
        emit PrimeRedeemedThroughMarket(msg.sender, primeBefore - prime.balanceOf(msg.sender), flowReleased);
    }

    function quotePrimeForFlow(uint256 flowVolume) external view returns (uint256) {
        return _quotePrime(flowVolume);
    }

    function supplyRatioBps() public view returns (uint256) {
        uint256 primeCap = prime.cap();
        if (primeCap == 0) return 10_000;
        return (prime.totalSupply() * 10_000) / primeCap;
    }

    function emissionSupplyRatioBps() public view returns (uint256) {
        uint256 emissionCap = prime.cap() - emissionExcludedSupply;
        if (emissionCap == 0) return 10_000;
        uint256 emissionSupply = _emissionSupply();
        return (emissionSupply * 10_000) / emissionCap;
    }

    function _emitPrime(address to, uint256 flowVolume) internal returns (uint256 minted) {
        minted = _quotePrime(flowVolume);
        if (minted > 0) {
            prime.protocolMint(to, minted);
        }
    }

    function _quotePrime(uint256 flowVolume) internal view returns (uint256) {
        uint256 primeCap = prime.cap();
        uint256 primeSupply = prime.totalSupply();
        if (flowVolume == 0 || primeSupply >= primeCap) return 0;

        uint256 rawEmission = (flowVolume * baseEmissionBps) / 10_000;
        uint256 emissionCap = primeCap - emissionExcludedSupply;
        uint256 emissionSupply = _emissionSupply();
        if (emissionSupply >= emissionCap) return 0;

        uint256 remainingBps = ((emissionCap - emissionSupply) * 10_000) / emissionCap;
        uint256 saturationBps = 10_000;
        for (uint256 i = 0; i < saturationPower; i++) {
            saturationBps = (saturationBps * remainingBps) / 10_000;
        }

        uint256 saturatedEmission = (rawEmission * saturationBps) / 10_000;
        uint256 availableCap = primeCap - primeSupply;
        return saturatedEmission < availableCap ? saturatedEmission : availableCap;
    }

    function _emissionSupply() internal view returns (uint256) {
        uint256 primeSupply = prime.totalSupply();
        if (primeSupply <= emissionExcludedSupply) return 0;
        return primeSupply - emissionExcludedSupply;
    }

    function _validateProtocolAddresses(IFlowToken flow_, IPrimeToken prime_, Reserve reserve_) internal view {
        if (
            address(flow_) == address(0) || address(prime_) == address(0) || address(reserve_) == address(0)
                || address(flow_) == address(prime_) || address(flow_) == address(reserve_) || address(prime_) == address(reserve_)
                || address(flow_).code.length == 0 || address(prime_).code.length == 0 || address(reserve_).code.length == 0
        ) revert InvalidProtocolAddress();
    }

    function _validateMarketParameters(
        IPrimeToken prime_,
        uint256 baseEmissionBps_,
        uint256 circulationRewardBps_,
        uint256 saturationPower_,
        uint256 emissionExcludedSupply_
    ) internal view {
        if (baseEmissionBps_ > 10_000 || circulationRewardBps_ > 10_000) revert InvalidMarketParameters();
        if (saturationPower_ > 10) revert SaturationPowerTooHigh();
        if (emissionExcludedSupply_ >= prime_.cap()) revert EmissionExcludedSupplyTooHigh();
    }
}
