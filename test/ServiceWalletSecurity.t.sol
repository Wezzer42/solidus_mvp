// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {FlowToken} from "../src/FlowToken.sol";
import {PrimeToken} from "../src/PrimeToken.sol";
import {Reserve} from "../src/Reserve.sol";
import {PrimeMarket} from "../src/PrimeMarket.sol";
import {IFlowToken} from "../src/interfaces/IFlowToken.sol";
import {IPrimeToken} from "../src/interfaces/IPrimeToken.sol";
import {TestExchange, IERC20Like} from "../src/testnet/TestExchange.sol";
import {TestToken} from "../src/testnet/TestToken.sol";
import {ProtocolDeployHelper} from "./helpers/ProtocolDeployHelper.sol";

contract ServiceWalletSecurityTest is Test, ProtocolDeployHelper {
    FlowToken internal flow;
    PrimeToken internal prime;
    Reserve internal reserve;
    PrimeMarket internal market;
    TestExchange internal exchange;
    TestToken internal testCoin;

    address internal faucet = address(0xFA0CE7);
    address internal alice = address(0xA11CE);

    function setUp() public {
        (flow, prime, reserve, market) = _deployProtocol(30 days, 0, 1, 0);
        exchange = new TestExchange(IERC20Like(address(flow)), address(prime));
        testCoin = new TestToken("Test Coin", "TEST", 1_000_000 ether);

        flow.fundServiceWallet(faucet, 100_000 ether);
        prime.setServiceWallet(faucet, true);
        flow.transfer(alice, 100_000 ether);
        testCoin.transfer(faucet, 10_000 ether);
    }

    function testServiceStatusCannotBeRemovedEvenByOwner() public {
        vm.expectRevert(FlowToken.ServiceWalletPermanent.selector);
        flow.setServiceWallet(faucet, false);
        vm.expectRevert(PrimeToken.ServiceWalletPermanent.selector);
        prime.setServiceWallet(faucet, false);
        assertTrue(flow.serviceWallets(faucet));
        assertTrue(prime.serviceWallets(faucet));
    }

    function testCannotFundOrRegisterServiceWalletAgain() public {
        vm.expectRevert(FlowToken.InvalidServiceWallet.selector);
        flow.fundServiceWallet(faucet, 1 ether);

        vm.expectRevert(FlowToken.InvalidServiceWallet.selector);
        flow.setServiceWallet(faucet, true);
    }

    function testCannotSendFlowToServiceWalletDirectlyOrThroughAllowance() public {
        vm.expectRevert(FlowToken.ServiceWalletInboundForbidden.selector);
        flow.transfer(faucet, 1 ether);

        flow.approve(alice, 1 ether);
        vm.prank(alice);
        vm.expectRevert(FlowToken.ServiceWalletInboundForbidden.selector);
        flow.transferFrom(address(this), faucet, 1 ether);
    }

    function testCannotSendReserveFlowToServiceWallet() public {
        vm.prank(address(reserve));
        vm.expectRevert(FlowToken.ServiceWalletInboundForbidden.selector);
        flow.reserveTransfer(faucet, 1 ether);
    }

    function testCannotBuyFlowIntoServiceWalletThroughTestExchange() public {
        flow.approve(address(exchange), 1_000 ether);
        uint256 orderId = exchange.placeFlowSellOrder(address(testCoin), 1_000 ether, 100 ether);

        vm.prank(faucet);
        testCoin.approve(address(exchange), 100 ether);
        vm.prank(faucet);
        vm.expectRevert(FlowToken.ServiceWalletInboundForbidden.selector);
        exchange.fillFlowSellOrder(orderId);

        (,,,, bool active) = exchange.orders(orderId);
        assertTrue(active, "failed fill must leave order active");
    }

    function testOutgoingFaucetDistributionIsOnlyAllowedFlowDirection() public {
        uint256 faucetBefore = flow.balanceOf(faucet);
        uint256 aliceBefore = flow.balanceOf(alice);
        uint256 reserveBefore = flow.balanceOf(address(reserve));
        uint256 primeBefore = prime.totalSupply();

        vm.prank(faucet);
        flow.transfer(alice, 1_000 ether);

        assertEq(flow.balanceOf(faucet), faucetBefore - 1_000 ether);
        assertEq(flow.balanceOf(alice), aliceBefore + 1_000 ether);
        assertEq(flow.balanceOf(address(reserve)), reserveBefore);
        assertEq(prime.totalSupply(), primeBefore);
    }

    function testFaucetCannotUsePrimeOrReceivePrimeByTransfer() public {
        vm.expectRevert(PrimeToken.PrimeIsNonTransferable.selector);
        prime.transfer(faucet, 1 ether);

        vm.prank(faucet);
        vm.expectRevert(PrimeToken.PrimeIsNonTransferable.selector);
        prime.approve(address(market), 1 ether);

        vm.prank(faucet);
        vm.expectRevert(PrimeMarket.ServiceWalletForbidden.selector);
        market.redeemPrime(1 ether);
    }

    function testProtocolOperatorCannotMintPrimeToFaucet() public {
        prime.setProtocolOperator(address(this), true);
        vm.expectRevert(PrimeToken.ServiceWalletForbidden.selector);
        prime.protocolMint(faucet, 1 ether);
        vm.expectRevert(PrimeToken.ServiceWalletForbidden.selector);
        prime.protocolBurn(faucet, 1 ether);
        assertEq(prime.balanceOf(faucet), 0);
    }

    function testWalletWithPrimeCannotBecomeServiceWallet() public {
        prime.setProtocolOperator(address(this), true);
        prime.protocolMint(alice, 1 ether);
        vm.expectRevert(PrimeToken.ServiceWalletForbidden.selector);
        prime.setServiceWallet(alice, true);
    }

    function testFaucetCannotBeChargedInactivityPressure() public {
        vm.warp(block.timestamp + 365 days);
        vm.expectRevert(FlowToken.ServiceWalletProtected.selector);
        flow.collectInactivityPressure(faucet);
    }

    function testReserveCannotBeChargedInactivityPressure() public {
        uint256 reserveBefore = flow.balanceOf(address(reserve));
        vm.warp(block.timestamp + 365 days);

        vm.expectRevert(FlowToken.ReserveProtected.selector);
        flow.collectInactivityPressure(address(reserve));

        assertEq(flow.balanceOf(address(reserve)), reserveBefore);
    }

    function testProtocolOperatorCannotMintOrBurnPrimeOnReserve() public {
        prime.setProtocolOperator(address(this), true);

        vm.expectRevert(PrimeToken.ServiceWalletForbidden.selector);
        prime.protocolMint(address(reserve), 1 ether);
        vm.expectRevert(PrimeToken.ServiceWalletForbidden.selector);
        prime.protocolBurn(address(reserve), 1 ether);

        assertEq(prime.balanceOf(address(reserve)), 0);
    }

    function testReserveReleaseHasNoFeeAndEmitsNoPrime() public {
        flow.seedReserve(500_000 ether);
        prime.setProtocolOperator(address(this), true);
        prime.protocolMint(alice, 10_000 ether);
        prime.setProtocolOperator(address(this), false);
        vm.roll(block.number + 1);

        uint256 reserveBefore = flow.balanceOf(address(reserve));
        uint256 activeBefore = flow.activeSupply();
        uint256 primeSupplyBefore = prime.totalSupply();
        uint256 alicePrimeBefore = prime.balanceOf(alice);
        (uint256 quote, uint256 burn) = reserve.quoteRedeemBurn(alicePrimeBefore);

        vm.prank(alice);
        uint256 released = reserve.redeemPrime(alicePrimeBefore);

        assertEq(released, quote);
        assertEq(reserveBefore - flow.balanceOf(address(reserve)), released);
        assertEq(flow.activeSupply() - activeBefore, released);
        assertEq(primeSupplyBefore - prime.totalSupply(), burn);
        assertEq(alicePrimeBefore - prime.balanceOf(alice), burn);
    }
}
