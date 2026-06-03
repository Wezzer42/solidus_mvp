// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {FlowToken} from "../../src/FlowToken.sol";
import {PrimeToken} from "../../src/PrimeToken.sol";
import {PrimeMarket} from "../../src/PrimeMarket.sol";
import {Reserve} from "../../src/Reserve.sol";
import {IFlowToken} from "../../src/interfaces/IFlowToken.sol";
import {IPrimeToken} from "../../src/interfaces/IPrimeToken.sol";

contract SmokeSolidus is Script {
    // ── Deprecated (v1 — no reserve pre-seed, old threshold redemption) ────────
    // address internal constant DEPRECATED_FLOW    = 0x136F24F4dBE9E14960104307Dc11AAab85B4B5C7;
    // address internal constant DEPRECATED_PRIME   = 0xfe27ff725e47ABDa0D2c35c3cbB9538700f6C9f8;
    // address internal constant DEPRECATED_RESERVE = 0xAC86181E356c326467140F2309eeae6c8fA84C03;

    // ── v3 — enumerable PRIME/FLOW market, dual-signal redemption, 50% reserve pre-seed (Base Sepolia)
    address internal constant MAIN_FLOW = 0xBC9c05E0397Ab2C52F08a3F86a13541AC5045F60;
    address internal constant MAIN_PRIME = 0x90a0535cB8Fbe144E4b975E4ba8570760074d374;
    address internal constant MAIN_RESERVE = 0x7501418DbBC6fBB8a7f60BACd07b02C13786bE66;
    address internal constant MAIN_MARKET = 0xBFcA4aBD77c90E355C6e257cb619F5562c4FeD3f;

    address internal constant ALICE = address(0xA11CE);

    function run() external {
        address deployer = vm.envAddress("WALLET");

        vm.startBroadcast(deployer);

        _checkMainOwnership(deployer);
        _checkIsolatedMechanics(deployer);

        vm.stopBroadcast();
    }

    function _checkMainOwnership(address deployer) internal {
        FlowToken mainFlow = FlowToken(MAIN_FLOW);
        PrimeToken mainPrime = PrimeToken(MAIN_PRIME);
        Reserve mainReserve = Reserve(MAIN_RESERVE);

        require(mainFlow.owner() == deployer, "main flow owner mismatch");
        require(mainPrime.owner() == deployer, "main prime owner mismatch");
        require(mainReserve.owner() == deployer, "main reserve owner mismatch");

        mainFlow.transferOwnership(deployer);
        mainFlow.acceptOwnership();
        require(mainFlow.owner() == deployer, "main flow ownership roundtrip failed");

        mainPrime.transferOwnership(deployer);
        mainPrime.acceptOwnership();
        require(mainPrime.owner() == deployer, "main prime ownership roundtrip failed");

        mainReserve.transferOwnership(deployer);
        mainReserve.acceptOwnership();
        require(mainReserve.owner() == deployer, "main reserve ownership roundtrip failed");
    }

    function _checkIsolatedMechanics(address deployer) internal {
        FlowToken flow = new FlowToken({
            maxSupply_: 1_000_000 ether, transferFeeBps_: 10, inactivityPeriod_: 0, inactivityFeeBps_: 100
        });
        PrimeToken prime = new PrimeToken(120_000 ether);
        Reserve reserve = new Reserve({
            flow_: IFlowToken(address(flow)),
            prime_: IPrimeToken(address(prime)),
            maxRedeemActiveRatioBps_: 9_000,
            minRedeemActiveRatioBps_: 4_000,
            maxReleaseBps_: 250,
            maxClaimPerPrime_: 5 ether
        });
        PrimeMarket market = new PrimeMarket({
            flow_: IFlowToken(address(flow)),
            prime_: IPrimeToken(address(prime)),
            reserve_: reserve,
            baseEmissionBps_: 50,
            circulationRewardBps_: 2_000,
            saturationPower_: 4,
            emissionExcludedSupply_: 0
        });

        reserve.setPrimeMarket(address(market));
        flow.configureProtocol(address(reserve), address(market));
        prime.setProtocolOperator(address(market), true);
        prime.setProtocolOperator(address(reserve), true);

        _checkInactivityPressure(flow, reserve);
        _checkRedeemAndMarket(flow, prime, reserve, market, deployer);
    }

    function _checkInactivityPressure(FlowToken flow, Reserve reserve) internal {
        flow.transfer(ALICE, 10_000 ether);

        uint256 aliceBefore = flow.balanceOf(ALICE);
        uint256 reserveBefore = flow.balanceOf(address(reserve));

        uint256 pressure = flow.collectInactivityPressure(ALICE);

        require(pressure > 0, "inactivity pressure was zero");
        require(flow.balanceOf(ALICE) == aliceBefore - pressure, "inactive account not charged");
        require(flow.balanceOf(address(reserve)) == reserveBefore + pressure, "reserve did not receive pressure");
    }

    function _checkRedeemAndMarket(
        FlowToken flow,
        PrimeToken prime,
        Reserve reserve,
        PrimeMarket market,
        address deployer
    ) internal {
        flow.seedReserve(500_000 ether);
        prime.setProtocolOperator(deployer, true);
        prime.protocolMint(deployer, 10_000 ether);
        prime.setProtocolOperator(deployer, false);

        uint256 redeemAmount = 1_000 ether;
        uint256 quote = reserve.quoteRedeem(redeemAmount);
        require(quote > 0, "redeem quote is zero");

        uint256 flowBefore = flow.balanceOf(deployer);
        uint256 primeBefore = prime.balanceOf(deployer);
        uint256 released = reserve.redeemPrime(redeemAmount, quote);
        require(released == quote, "redeem released unexpected amount");
        require(flow.balanceOf(deployer) == flowBefore + quote, "redeem did not return flow");
        require(prime.balanceOf(deployer) == primeBefore - redeemAmount, "redeem did not burn prime");

        _checkMarketOrder(reserve, market, deployer, redeemAmount);
    }

    function _checkMarketOrder(Reserve reserve, PrimeMarket market, address deployer, uint256 redeemAmount) internal {
        uint256 floor = reserve.quoteRedeem(redeemAmount);
        require(floor > 0, "order floor is zero");

        market.placePrimeSellOrder(redeemAmount, floor);
        (uint256 orderAmount, uint256 orderPrice) = market.sellOrders(deployer);
        require(orderAmount == redeemAmount && orderPrice == floor, "order not placed");
        require(market.activeOrderIdOf(deployer) == 1, "active order id not set");
        (address seller, uint256 listedPrime, uint256 listedPrice, bool active) = market.orders(1);
        require(
            seller == deployer && listedPrime == redeemAmount && listedPrice == floor && active, "order not enumerable"
        );

        market.cancelPrimeSellOrder();
        (uint256 cancelledAmount, uint256 cancelledPrice) = market.sellOrders(deployer);
        require(cancelledAmount == 0 && cancelledPrice == 0, "order not cancelled");
        (,,, bool cancelledActive) = market.orders(1);
        require(!cancelledActive, "enumerable order not cancelled");
    }
}
