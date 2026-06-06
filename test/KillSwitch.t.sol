// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {FlowToken} from "../src/FlowToken.sol";
import {PrimeToken} from "../src/PrimeToken.sol";
import {Reserve} from "../src/Reserve.sol";
import {PrimeMarket} from "../src/PrimeMarket.sol";
import {ProtocolUpgradeable} from "../src/upgrade/ProtocolUpgradeable.sol";
import {ProtocolDeployHelper} from "./helpers/ProtocolDeployHelper.sol";

contract KillSwitchTest is Test, ProtocolDeployHelper {
    FlowToken internal flow;
    PrimeToken internal prime;
    Reserve internal reserve;
    PrimeMarket internal market;

    address internal alice = address(0xA11CE);
    address internal bob = address(0xB0B);

    function setUp() public {
        (flow, prime, reserve, market) = _deployProtocol(30 days, 0, 1, 0);
        flow.transfer(alice, 50_000 ether);
        flow.transfer(bob, 50_000 ether);
    }

    function _pauseAll() internal {
        flow.pauseProtocol();
        prime.pauseProtocol();
        reserve.pauseProtocol();
        market.pauseProtocol();
    }

    function _unpauseAll() internal {
        flow.unpauseProtocol();
        prime.unpauseProtocol();
        reserve.unpauseProtocol();
        market.unpauseProtocol();
    }

    function testOwnerCanPauseAndUnpause() public {
        _pauseAll();
        assertTrue(flow.protocolPaused());
        assertTrue(prime.protocolPaused());
        assertTrue(reserve.protocolPaused());
        assertTrue(market.protocolPaused());

        _unpauseAll();
        assertFalse(flow.protocolPaused());
        assertFalse(prime.protocolPaused());
        assertFalse(reserve.protocolPaused());
        assertFalse(market.protocolPaused());
    }

    function testNonOwnerCannotPause() public {
        vm.prank(alice);
        vm.expectRevert(ProtocolUpgradeable.NotOwner.selector);
        flow.pauseProtocol();
    }

    function testPauseBlocksFlowTransfers() public {
        _pauseAll();

        vm.prank(alice);
        vm.expectRevert(ProtocolUpgradeable.ProtocolIsPaused.selector);
        flow.transfer(bob, 1 ether);
    }

    function testPauseBlocksRedeemAndMarketTrades() public {
        _mintPrime(address(this), 1_000 ether);
        market.placePrimeSellOrder(100 ether, 1_000 ether);
        _pauseAll();

        vm.expectRevert(ProtocolUpgradeable.ProtocolIsPaused.selector);
        market.redeemPrime(10 ether);

        vm.prank(alice);
        flow.approve(address(market), 1_000 ether);
        vm.prank(alice);
        vm.expectRevert(ProtocolUpgradeable.ProtocolIsPaused.selector);
        market.buyPrimeFromUser(address(this));
    }

    function testPauseBlocksPrimeMint() public {
        _pauseAll();
        prime.setProtocolOperator(address(this), true);
        vm.expectRevert(ProtocolUpgradeable.ProtocolIsPaused.selector);
        prime.protocolMint(alice, 1 ether);
        prime.setProtocolOperator(address(this), false);
    }

    function testPauseBlocksOwnerReserveSeeding() public {
        _pauseAll();
        vm.expectRevert(ProtocolUpgradeable.ProtocolIsPaused.selector);
        flow.seedReserve(1_000 ether);
    }

    function testPauseWorksAfterFreeze() public {
        flow.freezeProtocol();
        prime.freezeProtocol();
        reserve.freezeProtocol();
        market.freezeProtocol();

        _pauseAll();
        assertTrue(flow.protocolPaused());

        vm.prank(alice);
        vm.expectRevert(ProtocolUpgradeable.ProtocolIsPaused.selector);
        flow.transfer(bob, 1 ether);

        _unpauseAll();
        vm.prank(alice);
        flow.transfer(bob, 1 ether);
    }

    function _mintPrime(address to, uint256 amount) internal {
        prime.setProtocolOperator(address(this), true);
        prime.protocolMint(to, amount);
        prime.setProtocolOperator(address(this), false);
    }
}
