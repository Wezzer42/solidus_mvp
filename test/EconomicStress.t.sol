// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {FlowToken} from "../src/FlowToken.sol";
import {PrimeToken} from "../src/PrimeToken.sol";
import {Reserve} from "../src/Reserve.sol";
import {PrimeMarket} from "../src/PrimeMarket.sol";
import {IFlowToken} from "../src/interfaces/IFlowToken.sol";
import {IPrimeToken} from "../src/interfaces/IPrimeToken.sol";
import {ProtocolDeployHelper} from "./helpers/ProtocolDeployHelper.sol";

contract EconomicStressTest is Test, ProtocolDeployHelper {
    FlowToken internal flow;
    PrimeToken internal prime;
    Reserve internal reserve;
    PrimeMarket internal market;

    address internal alice = address(0xA11CE);
    address internal bob = address(0xB0B);

    function setUp() public {
        (flow, prime, reserve, market) = _deployProtocol(30 days, 0, 1, 0);

        _mintPrime(address(this), 24_000 ether);
        flow.seedReserve(500_000 ether);
    }

    function testEconomic_WashMiningIsBoundedAndDecays() public {
        flow.transfer(alice, 50_000 ether);
        flow.transfer(bob, 50_000 ether);

        uint256 amount = 10 ether;
        uint256 rewardVolume = (amount * market.circulationRewardBps()) / 10_000;
        uint256 initialQuote = market.quotePrimeForFlow(rewardVolume);
        uint256 primeBefore = prime.totalSupply();
        uint256 reserveBefore = flow.balanceOf(address(reserve));

        for (uint256 i = 0; i < 1_000; i++) {
            vm.prank(alice);
            flow.transfer(bob, amount);
            vm.prank(bob);
            flow.transfer(alice, amount);
        }

        uint256 grossVolume = amount * 2_000;
        uint256 rawEmissionLimit =
            (((grossVolume * market.circulationRewardBps()) / 10_000) * market.baseEmissionBps()) / 10_000;
        uint256 minted = prime.totalSupply() - primeBefore;
        uint256 fees = flow.balanceOf(address(reserve)) - reserveBefore;

        assertLe(minted, rawEmissionLimit, "wash cannot exceed raw emission");
        assertLe(market.quotePrimeForFlow(rewardVolume), initialQuote, "marginal emission must decay");
        assertEq(fees, (grossVolume * flow.transferFeeBps()) / 10_000, "every wash leg pays reserve fee");
        _assertFlowInvariant();
    }

    function testEconomic_SybilSplittingCannotIncreaseEmission() public {
        uint256 grossVolume = 10_000 ether;
        uint256 rewardVolume = (grossVolume * market.circulationRewardBps()) / 10_000;
        uint256 singleTransferQuote = market.quotePrimeForFlow(rewardVolume);
        uint256 primeBefore = prime.balanceOf(address(this));

        for (uint256 i = 0; i < 100; i++) {
            flow.transfer(address(uint160(1_000 + i)), grossVolume / 100);
        }

        uint256 splitTransferMint = prime.balanceOf(address(this)) - primeBefore;
        assertLe(splitTransferMint, singleTransferQuote, "splitting volume cannot improve PRIME reward");
        _assertFlowInvariant();
    }

    function testEconomic_MintRedeemLoopCannotCreateFlow() public {
        flow.transfer(alice, 100_000 ether);
        flow.transfer(bob, 100_000 ether);

        uint256 totalSupplyBefore = flow.totalSupply();
        uint256 reserveStart = flow.balanceOf(address(reserve));
        uint256 totalReleased;

        for (uint256 i = 0; i < 100; i++) {
            address sender = i % 2 == 0 ? alice : bob;
            address receiver = i % 2 == 0 ? bob : alice;

            vm.prank(sender);
            flow.transfer(receiver, 100 ether);

            uint256 senderPrime = prime.balanceOf(sender);
            uint256 quote = reserve.quoteRedeem(senderPrime);
            if (quote > 0) {
                vm.roll(block.number + 1);
                vm.prank(sender);
                totalReleased += market.redeemPrime(senderPrime);
            }
        }

        assertEq(flow.totalSupply(), totalSupplyBefore, "loop cannot mint FLOW");
        assertLe(totalReleased, reserveStart + 10 ether, "release cannot exceed reserve plus loop fees");
        assertLe(prime.totalSupply(), prime.cap());
        _assertFlowInvariant();
    }

    function testEconomic_DeadEconomyCanRecoverWhenPrimeIsRedeemed() public {
        flow.seedReserve(450_000 ether);
        uint256 activeBefore = flow.activeSupply();
        assertEq(activeBefore, 50_000 ether);

        for (uint256 i = 0; i < 100; i++) {
            uint256 holderPrime = prime.balanceOf(address(this));
            if (holderPrime == 0) break;

            uint256 payoutPerPrime = reserve.linearPayoutPerPrime(reserve.activeRatioBps());
            uint256 blockBudget = (flow.balanceOf(address(reserve)) * reserve.maxReleaseBps()) / 10_000;
            uint256 primeForBudget = (blockBudget * 1e18) / payoutPerPrime;
            uint256 redeemAmount = primeForBudget < holderPrime ? primeForBudget : holderPrime;
            if (reserve.quoteRedeem(redeemAmount) == 0) break;

            vm.roll(block.number + 1);
            reserve.redeemPrime(redeemAmount);
        }

        assertGt(flow.activeSupply(), activeBefore, "PRIME redemption must restore active FLOW");
        _assertFlowInvariant();
    }

    function testEconomic_HoarderCannotStopEmissionButCanRefuseRecovery() public {
        uint256 targetWhaleSupply = (prime.cap() * 8_000) / 10_000;
        _mintPrime(alice, targetWhaleSupply - prime.totalSupply());

        uint256 reserveBefore = flow.balanceOf(address(reserve));
        uint256 activeBefore = flow.activeSupply();
        uint256 rewardVolume = (1_000 ether * market.circulationRewardBps()) / 10_000;

        assertGt(market.quotePrimeForFlow(rewardVolume), 0, "80% holder cannot fully stop emission");

        vm.warp(block.timestamp + 365 days);
        assertEq(flow.balanceOf(address(reserve)), reserveBefore, "reserve does not release without redemption");
        assertEq(flow.activeSupply(), activeBefore, "hoarder can socially refuse recovery");
    }

    function testEconomic_MassRedeemNeverExceedsBlockBudget() public {
        uint256 holders = 50;
        uint256 amountPerHolder = 1_000 ether;
        for (uint256 i = 0; i < holders; i++) {
            _mintPrime(address(uint160(10_000 + i)), amountPerHolder);
        }

        uint256 reserveBefore = flow.balanceOf(address(reserve));
        uint256 blockBudget = (reserveBefore * reserve.maxReleaseBps()) / 10_000;
        uint256 totalReleased;

        for (uint256 i = 0; i < holders; i++) {
            address holder = address(uint160(10_000 + i));
            uint256 quote = reserve.quoteRedeem(amountPerHolder);
            if (quote == 0) continue;
            vm.prank(holder);
            totalReleased += reserve.redeemPrime(amountPerHolder);
        }

        assertLe(totalReleased, blockBudget);
        assertEq(flow.balanceOf(address(reserve)), reserveBefore - totalReleased);
        _assertFlowInvariant();
    }

    function testEconomic_FounderShareDilutesButRemainsPositive() public {
        flow.transfer(alice, 100_000 ether);
        flow.transfer(bob, 100_000 ether);
        uint256 founderPrime = prime.balanceOf(address(this));
        uint256 founderShareBefore = (founderPrime * 1e18) / prime.totalSupply();

        for (uint256 i = 0; i < 1_000; i++) {
            vm.prank(alice);
            flow.transfer(bob, 10 ether);
            vm.prank(bob);
            flow.transfer(alice, 10 ether);
        }

        uint256 founderShareAfter = (founderPrime * 1e18) / prime.totalSupply();
        assertGt(founderShareAfter, 0);
        assertLt(founderShareAfter, founderShareBefore, "community activity dilutes founder share");
    }

    function testEconomic_FounderCanGraduallyReleaseMostSeededReserve() public {
        uint256 reserveBefore = flow.balanceOf(address(reserve));

        for (uint256 i = 0; i < 500; i++) {
            vm.roll(block.number + 1);
            uint256 founderPrime = prime.balanceOf(address(this));
            if (founderPrime == 0 || flow.balanceOf(address(reserve)) == 0) break;

            uint256 payoutPerPrime = reserve.linearPayoutPerPrime(reserve.activeRatioBps());
            uint256 blockBudget = (flow.balanceOf(address(reserve)) * reserve.maxReleaseBps()) / 10_000;
            uint256 optimalPrime = (blockBudget * 1e18) / payoutPerPrime;
            uint256 redeemAmount = optimalPrime < founderPrime ? optimalPrime : founderPrime;
            if (reserve.quoteRedeem(redeemAmount) == 0) break;

            reserve.redeemPrime(redeemAmount);
        }

        assertLt(flow.balanceOf(address(reserve)), reserveBefore / 100, "founder power can release over 99% of seed");
        _assertFlowInvariant();
    }

    function testEconomic_EarlyImmediateRedeemLoopHasPositiveFlowPnl() public {
        flow.transfer(alice, 100_000 ether);
        flow.transfer(bob, 100_000 ether);
        uint256 attackerFlowBefore = flow.balanceOf(alice) + flow.balanceOf(bob);

        for (uint256 i = 0; i < 100; i++) {
            address sender = i % 2 == 0 ? alice : bob;
            address receiver = i % 2 == 0 ? bob : alice;
            vm.prank(sender);
            flow.transfer(receiver, 100 ether);

            uint256 earned = prime.balanceOf(sender);
            if (earned == 0) continue;
            vm.roll(block.number + 1);
            vm.prank(sender);
            market.redeemPrime(earned);
        }

        uint256 attackerFlowAfter = flow.balanceOf(alice) + flow.balanceOf(bob);
        assertGt(attackerFlowAfter, attackerFlowBefore, "Prime Rush subsidizes early immediate redemption");
        _assertFlowInvariant();
    }

    function _mintPrime(address to, uint256 amount) internal {
        prime.setProtocolOperator(address(this), true);
        prime.protocolMint(to, amount);
        prime.setProtocolOperator(address(this), false);
    }

    function _assertFlowInvariant() internal view {
        assertEq(flow.activeSupply() + flow.balanceOf(address(reserve)), flow.totalSupply());
    }
}
