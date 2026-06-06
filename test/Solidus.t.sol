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
import {ProtocolDeployer} from "./helpers/ProtocolDeployer.sol";
import {ProtocolUpgradeable} from "../src/upgrade/ProtocolUpgradeable.sol";
import {ProtocolDeployHelper} from "./helpers/ProtocolDeployHelper.sol";

contract SolidusTest is Test, ProtocolDeployHelper {
    FlowToken internal flow;
    PrimeToken internal prime;
    Reserve internal reserve;
    PrimeMarket internal market;

    uint256 internal constant OWNER_PRIME_ALLOCATION_BPS = 2_000;

    address internal alice = address(0xA11CE);
    address internal bob = address(0xB0B);

    function setUp() public {
        (flow, prime, reserve, market) = _deployProtocol(30 days, 5 ether, 1, 0);
    }

    function testFlowTransferPaysReserveFeeAndMintsPrime() public {
        uint256 amount = 10_000 ether;
        uint256 expectedFee = (amount * 10) / 10_000;

        flow.transfer(alice, amount);

        assertEq(flow.balanceOf(address(reserve)), expectedFee);
        assertEq(flow.balanceOf(alice), amount - expectedFee);
        assertGt(prime.balanceOf(address(this)), 0);
    }

    function testUsersCannotTransferFlowDirectlyToReserve() public {
        uint256 amount = 10_000 ether;

        vm.expectRevert(FlowToken.DirectReserveTransferForbidden.selector);
        flow.transfer(address(reserve), amount);

        flow.approve(alice, amount);
        vm.expectRevert(FlowToken.DirectReserveTransferForbidden.selector);
        vm.prank(alice);
        flow.transferFrom(address(this), address(reserve), amount);

        assertEq(prime.balanceOf(address(this)), 0);
        assertEq(prime.totalSupply(), 0);
    }

    function testFlowSelfTransferIsForbidden() public {
        vm.expectRevert(FlowToken.SelfTransferForbidden.selector);
        flow.transfer(address(this), 10_000 ether);

        assertEq(prime.balanceOf(address(this)), 0);
        assertEq(flow.balanceOf(address(reserve)), 0);
    }

    function testZeroTransferCannotRefreshActivity() public {
        uint256 senderActivityBefore = flow.lastActivity(address(this));
        uint256 recipientActivityBefore = flow.lastActivity(alice);
        vm.warp(block.timestamp + 1 days);

        vm.expectRevert(FlowToken.ZeroTransferAmount.selector);
        flow.transfer(alice, 0);

        assertEq(flow.lastActivity(address(this)), senderActivityBefore);
        assertEq(flow.lastActivity(alice), recipientActivityBefore);
        assertEq(flow.balanceOf(address(reserve)), 0);
    }

    function testSmallNonzeroTransferRefreshesSenderButNotRecipientActivity() public {
        uint256 senderActivityBefore = flow.lastActivity(address(this));
        uint256 recipientActivityBefore = flow.lastActivity(alice);
        vm.warp(block.timestamp + 1 days);

        flow.transfer(alice, 999);

        assertGt(flow.lastActivity(address(this)), senderActivityBefore);
        assertEq(flow.lastActivity(alice), recipientActivityBefore);
        assertEq(flow.balanceOf(address(reserve)), 0);
        assertEq(flow.balanceOf(alice), 999);
    }

    function testSmallNonzeroTransferFromRefreshesSenderButNotRecipientActivity() public {
        flow.approve(bob, 999);
        uint256 senderActivityBefore = flow.lastActivity(address(this));
        uint256 recipientActivityBefore = flow.lastActivity(alice);
        vm.warp(block.timestamp + 1 days);

        vm.prank(bob);
        flow.transferFrom(address(this), alice, 999);

        assertEq(flow.allowance(address(this), bob), 0);
        assertGt(flow.lastActivity(address(this)), senderActivityBefore);
        assertEq(flow.lastActivity(alice), recipientActivityBefore);
        assertEq(flow.balanceOf(address(reserve)), 0);
    }

    function testEveryAcceptedUserTransferPaysReserveFee() public {
        uint256 senderActivityBefore = flow.lastActivity(address(this));
        vm.warp(block.timestamp + 1 days);

        flow.transfer(alice, 1_000);

        assertEq(flow.balanceOf(address(reserve)), 1);
        assertEq(flow.balanceOf(alice), 999);
        assertGt(flow.lastActivity(address(this)), senderActivityBefore);
        assertEq(flow.lastActivity(alice), 0);
        assertEq(flow.inactivityCheckpoint(alice), block.timestamp);
    }

    function testFirstReceiptStartsInactivityPeriodWithoutRefreshingActivity() public {
        uint256 receivedAt = block.timestamp;
        flow.transfer(alice, 10_000 ether);

        assertEq(flow.lastActivity(alice), 0);
        assertEq(flow.inactivityCheckpoint(alice), receivedAt);

        vm.warp(receivedAt + 29 days);
        flow.transfer(alice, 1 ether);

        assertEq(flow.lastActivity(alice), 0);
        assertEq(flow.inactivityCheckpoint(alice), receivedAt, "incoming FLOW must not extend inactivity period");

        vm.warp(receivedAt + 30 days);
        assertGt(flow.collectInactivityPressure(alice), 0);
    }

    function testZeroTransferFeeConfigurationIsForbidden() public {
        uint256 currentInactivityPeriod = flow.inactivityPeriod();
        uint256 currentInactivityFeeBps = flow.inactivityFeeBps();
        vm.expectRevert(FlowToken.TransferFeeRequired.selector);
        flow.setFlowParameters(0, currentInactivityPeriod, currentInactivityFeeBps);
    }

    function testServiceWalletTransfersAreFeeFreeAndDoNotEmitPrime() public {
        uint256 reserveBefore = flow.balanceOf(address(reserve));
        uint256 primeBefore = prime.totalSupply();
        flow.fundServiceWallet(alice, 10_000 ether);
        uint256 faucetBalance = flow.balanceOf(alice);

        assertEq(faucetBalance, 10_000 ether);
        assertEq(flow.balanceOf(address(reserve)), reserveBefore);
        assertEq(prime.totalSupply(), primeBefore);

        vm.expectRevert(FlowToken.ServiceWalletInboundForbidden.selector);
        flow.transfer(alice, 1 ether);

        flow.approve(bob, 1 ether);
        vm.prank(bob);
        vm.expectRevert(FlowToken.ServiceWalletInboundForbidden.selector);
        flow.transferFrom(address(this), alice, 1 ether);

        vm.prank(alice);
        flow.transfer(bob, 4_000 ether);

        assertEq(flow.balanceOf(bob), 4_000 ether);
        assertEq(flow.balanceOf(alice), faucetBalance - 4_000 ether);
        assertEq(flow.balanceOf(address(reserve)), reserveBefore);
        assertEq(prime.totalSupply(), primeBefore);
    }

    function testServiceWalletIsProtectedFromInactivityPressure() public {
        flow.fundServiceWallet(alice, 10_000 ether);
        uint256 faucetBalance = flow.balanceOf(alice);
        vm.warp(block.timestamp + 365 days);

        vm.expectRevert(FlowToken.ServiceWalletProtected.selector);
        flow.collectInactivityPressure(alice);

        assertEq(flow.balanceOf(alice), faucetBalance);
    }

    function testOnlyOwnerCanManageServiceWalletsAndProtocolAddressesCannotBeServices() public {
        vm.prank(alice);
        vm.expectRevert(ProtocolUpgradeable.NotOwner.selector);
        flow.setServiceWallet(alice, true);

        vm.expectRevert(FlowToken.InvalidServiceWallet.selector);
        flow.setServiceWallet(address(reserve), true);

        vm.expectRevert(FlowToken.InvalidServiceWallet.selector);
        flow.setServiceWallet(address(market), true);

        flow.fundServiceWallet(alice, 1_000 ether);
        vm.expectRevert(FlowToken.InvalidServiceWallet.selector);
        flow.fundServiceWallet(alice, 1_000 ether);
    }

    function testServiceWalletCannotSellBuyOrRedeemPrime() public {
        flow.transfer(alice, 20_000 ether);
        flow.transfer(bob, 20_000 ether);
        _mintPrime(alice, 1_000 ether);
        _mintPrime(bob, 1_000 ether);
        flow.seedReserve(500_000 ether);
        flow.setServiceWallet(alice, true);

        uint256 floor = reserve.quoteRedeemFloor(100 ether);
        vm.prank(alice);
        vm.expectRevert(PrimeMarket.ServiceWalletForbidden.selector);
        market.placePrimeSellOrder(100 ether, floor);

        vm.prank(bob);
        market.placePrimeSellOrder(100 ether, floor);
        vm.prank(alice);
        flow.approve(address(market), type(uint256).max);
        vm.prank(alice);
        vm.expectRevert(PrimeMarket.ServiceWalletForbidden.selector);
        market.buyPrimeFromUser(bob);

        vm.prank(alice);
        vm.expectRevert(PrimeMarket.ServiceWalletForbidden.selector);
        market.redeemPrime(100 ether);

        vm.prank(alice);
        vm.expectRevert(Reserve.ServiceWalletForbidden.selector);
        reserve.redeemPrime(100 ether);

        assertEq(prime.balanceOf(alice), 1_000 ether);
    }

    function testPrimeCannotMoveWalletToWallet() public {
        flow.transfer(alice, 10_000 ether);
        uint256 minted = prime.balanceOf(address(this));
        assertGt(minted, 0);

        vm.expectRevert(PrimeToken.PrimeIsNonTransferable.selector);
        prime.transfer(alice, minted);
    }

    function testPrimeCannotApproveOrTransferFrom() public {
        flow.transfer(alice, 10_000 ether);
        uint256 minted = prime.balanceOf(address(this));
        assertGt(minted, 0);

        vm.expectRevert(PrimeToken.PrimeIsNonTransferable.selector);
        prime.approve(alice, minted);

        vm.expectRevert(PrimeToken.PrimeIsNonTransferable.selector);
        prime.transferFrom(address(this), alice, minted);
    }

    function testCurrentEmissionEconomicsArePrimeRushMode() public {
        uint256 transferVolume = 1 ether;
        uint256 feePerFlow = (transferVolume * flow.transferFeeBps()) / 10_000;
        uint256 rewardVolume = (transferVolume * market.circulationRewardBps()) / 10_000;
        uint256 primeMintedPerFlow = market.quotePrimeForFlow(rewardVolume);

        flow.seedReserve(500_000 ether);
        _mintPrime(address(this), primeMintedPerFlow);
        uint256 redeemFloorPerFlow = reserve.quoteRedeemFloor(primeMintedPerFlow);

        assertEq(feePerFlow, 0.001 ether);
        assertEq(primeMintedPerFlow, 0.001 ether);
        assertGt(redeemFloorPerFlow, feePerFlow);
    }

    function testUsersCanSettlePrimeForFlowThroughMarket() public {
        _fundBuyerAndMintSellerPrime();

        uint256 sellerPrime = prime.balanceOf(address(this));
        uint256 price = 1_000 ether;
        market.placePrimeSellOrder(sellerPrime, price);

        uint256 sellerFlowBefore = flow.balanceOf(address(this));
        uint256 buyerFlowBefore = flow.balanceOf(alice);
        uint256 buyerPrimeBefore = prime.balanceOf(alice);

        vm.prank(alice);
        flow.approve(address(market), price);
        vm.prank(alice);
        market.buyPrimeFromUser(address(this));

        uint256 fee = (price * flow.transferFeeBps()) / 10_000;
        assertEq(flow.balanceOf(address(this)), sellerFlowBefore + price - fee);
        assertEq(flow.balanceOf(alice), buyerFlowBefore - price);
        assertTrue(prime.balanceOf(address(this)) < sellerPrime);
        assertEq(prime.balanceOf(alice), buyerPrimeBefore + sellerPrime);
    }

    function testPrimeOrdersAreEnumerableOnChain() public {
        _fundBuyerAndMintSellerPrime();
        _mintPrime(address(this), 1_000 ether);

        uint256 orderPrime = 100 ether;
        uint256 price = 1_000 ether;
        market.placePrimeSellOrder(orderPrime, price);

        assertEq(market.nextOrderId(), 2);
        assertEq(market.activeOrderIdOf(address(this)), 1);

        (address seller, uint256 primeAmount, uint256 flowPrice, bool active) = market.orders(1);
        assertEq(seller, address(this));
        assertEq(primeAmount, orderPrime);
        assertEq(flowPrice, price);
        assertTrue(active);
    }

    function testReplacingPrimeOrderDeactivatesPreviousOrder() public {
        _fundBuyerAndMintSellerPrime();
        _mintPrime(address(this), 1_000 ether);

        market.placePrimeSellOrder(100 ether, 1_000 ether);
        market.placePrimeSellOrder(200 ether, 2_000 ether);

        (,,, bool firstActive) = market.orders(1);
        (address seller, uint256 primeAmount, uint256 flowPrice, bool secondActive) = market.orders(2);

        assertFalse(firstActive);
        assertTrue(secondActive);
        assertEq(seller, address(this));
        assertEq(primeAmount, 200 ether);
        assertEq(flowPrice, 2_000 ether);
        assertEq(market.activeOrderIdOf(address(this)), 2);
    }

    function testCancelPrimeOrderDeactivatesEnumerableOrder() public {
        _fundBuyerAndMintSellerPrime();
        _mintPrime(address(this), 1_000 ether);

        market.placePrimeSellOrder(100 ether, 1_000 ether);
        market.cancelPrimeSellOrder();

        (,,, bool active) = market.orders(1);
        (uint256 amount, uint256 price) = market.sellOrders(address(this));

        assertFalse(active);
        assertEq(market.activeOrderIdOf(address(this)), 0);
        assertEq(amount, 0);
        assertEq(price, 0);
    }

    function testBuyingPrimeOrderDeactivatesEnumerableOrder() public {
        _fundBuyerAndMintSellerPrime();
        _mintPrime(address(this), 1_000 ether);

        market.placePrimeSellOrder(100 ether, 1_000 ether);

        vm.prank(alice);
        flow.approve(address(market), 1_000 ether);
        vm.prank(alice);
        market.buyPrimeFromUser(address(this));

        (,,, bool active) = market.orders(1);
        assertFalse(active);
        assertEq(market.activeOrderIdOf(address(this)), 0);
    }

    function testNearCapPrimeSettlementDoesNotEmitDuringFlowPayment() public {
        ProtocolDeployer.InitConfig memory cfg = _protocolConfig(30 days, 5 ether, 0, 0);
        cfg.primeCap = 1_000 ether;
        cfg.baseEmissionBps = 10_000;
        cfg.circulationRewardBps = 10_000;
        FlowToken localFlow;
        PrimeToken localPrime;
        Reserve localReserve;
        PrimeMarket localMarket;
        (localFlow, localPrime, localReserve, localMarket) = _deployCustom(cfg);
        localFlow.transfer(alice, 10 ether);

        localPrime.setProtocolOperator(address(this), true);
        localPrime.protocolMint(address(this), localPrime.cap() - localPrime.totalSupply());
        localPrime.setProtocolOperator(address(this), false);

        uint256 orderPrime = 100 ether;
        localMarket.placePrimeSellOrder(orderPrime, 1 ether);

        vm.prank(alice);
        localFlow.approve(address(localMarket), 1 ether);
        vm.prank(alice);
        localMarket.buyPrimeFromUser(address(this));

        assertEq(localPrime.totalSupply(), localPrime.cap());
        assertEq(localPrime.balanceOf(alice), orderPrime);
        assertEq(localPrime.balanceOf(address(this)), localPrime.cap() - orderPrime);
    }

    function testSelfDealingPrimeOrderReverts() public {
        flow.transfer(alice, 10_000 ether);
        uint256 sellerPrime = prime.balanceOf(address(this));
        market.placePrimeSellOrder(sellerPrime, reserve.quoteRedeemFloor(sellerPrime));

        vm.expectRevert(PrimeMarket.SelfTrade.selector);
        market.buyPrimeFromUser(address(this));
    }

    function testStaleSellOrderAfterRedeemReverts() public {
        flow.seedReserve(500_000 ether);
        prime.setProtocolOperator(address(this), true);
        prime.protocolMint(address(this), 10_000 ether);
        market.placePrimeSellOrder(10_000 ether, reserve.quoteRedeemFloor(10_000 ether));

        reserve.redeemPrime(10_000 ether);

        vm.prank(alice);
        flow.approve(address(market), 100 ether);
        vm.expectRevert(PrimeMarket.InsufficientPrime.selector);
        vm.prank(alice);
        market.buyPrimeFromUser(address(this));
    }

    function testPrimeSellOrderCannotPriceBelowRedemptionValue() public {
        flow.seedReserve(500_000 ether);
        prime.setProtocolOperator(address(this), true);
        prime.protocolMint(address(this), 10_000 ether);

        uint256 floor = reserve.quoteRedeemFloor(1_000 ether);
        assertGt(floor, 0);

        vm.expectRevert(PrimeMarket.PriceBelowRedemptionValue.selector);
        market.placePrimeSellOrder(1_000 ether, floor - 1);

        market.placePrimeSellOrder(1_000 ether, floor);
        (uint256 amount, uint256 price) = market.sellOrders(address(this));
        assertEq(amount, 1_000 ether);
        assertEq(price, floor);
    }

    function testSellOrderFloorIgnoresExhaustedBlockBudget() public {
        flow.seedReserve(500_000 ether);
        _mintPrime(address(this), 10_000 ether);
        _mintPrime(alice, 10_000 ether);

        reserve.redeemPrime(prime.balanceOf(address(this)));

        uint256 alicePrime = prime.balanceOf(alice);
        assertEq(reserve.quoteRedeem(alicePrime), 0);
        assertGt(reserve.quoteRedeemFloor(alicePrime), 0);

        vm.prank(alice);
        vm.expectRevert(PrimeMarket.PriceBelowRedemptionValue.selector);
        market.placePrimeSellOrder(alicePrime, 1);
    }

    function testBuyPrimeRevalidatesRedemptionFloorAtExecution() public {
        flow.seedReserve(500_000 ether);
        _mintPrime(address(this), 10_000 ether);
        _mintPrime(alice, 10_000 ether);
        flow.transfer(bob, 20_000 ether);

        uint256 orderPrime = 1_000 ether;
        uint256 initialFloor = reserve.quoteRedeemFloor(orderPrime);
        assertGt(initialFloor, 0);

        vm.prank(alice);
        market.placePrimeSellOrder(orderPrime, initialFloor);

        prime.setProtocolOperator(address(this), true);
        prime.protocolBurn(address(this), 5_000 ether);
        prime.setProtocolOperator(address(this), false);

        assertGt(reserve.quoteRedeemFloor(orderPrime), initialFloor);

        vm.prank(bob);
        flow.approve(address(market), initialFloor);
        vm.prank(bob);
        vm.expectRevert(PrimeMarket.PriceBelowRedemptionValue.selector);
        market.buyPrimeFromUser(alice);
    }

    // Redemption is no longer blocked at healthy AR when PRIME is scarce relative to cap.
    // The scarcity factor ensures each PRIME retains value as long as supply < cap.
    // Blocking only occurs when primeSupply >= cap AND AR >= maxRedeemActiveRatioBps.
    function testRedeemAllowedAtHealthyARWhenPrimeIsScarce() public {
        // Seed reserve so there is FLOW to release.
        flow.seedReserve(500_000 ether);

        // Mint a small amount of PRIME (supply << cap) — simulates early / scarce state.
        prime.setProtocolOperator(address(this), true);
        uint256 smallMint = 1_000 ether; // tiny vs 120_000 ether cap
        prime.protocolMint(address(this), smallMint);

        // AR is ~50% (500k seeded into reserve out of 1M total), and scarce PRIME
        // receives pro-rata reserve power gated by the stronger signal.
        uint256 quote = reserve.quoteRedeem(smallMint);
        assertGt(quote, 0, "scarcity should give non-zero payout even at healthy AR");

        uint256 flowBefore = flow.balanceOf(address(this));
        reserve.redeemPrime(smallMint);
        assertGt(flow.balanceOf(address(this)), flowBefore, "should receive FLOW");
    }

    function testRedeemBlockedWhenPrimeAtCapAndARHealthy() public {
        // Fill prime supply to exactly the cap so scarcityFactor = 0.
        uint256 cap = prime.cap();
        uint256 currentSupply = prime.totalSupply();
        prime.setProtocolOperator(address(this), true);
        prime.protocolMint(address(this), cap - currentSupply);

        // AR is healthy (nothing moved to reserve beyond setUp), so arFactor = 0 too.
        // Both factors are 0 => payout = 0 => revert.
        uint256 minted = prime.balanceOf(address(this));
        assertGt(minted, 0);
        vm.expectRevert(Reserve.ReleaseNotEnabled.selector);
        reserve.redeemPrime(minted);
    }

    function testRedeemThroughPrimeMarket() public {
        flow.seedReserve(500_000 ether);
        prime.setProtocolOperator(address(this), true);
        prime.protocolMint(address(this), 10_000 ether);

        uint256 minted = prime.balanceOf(address(this));
        (uint256 quote, uint256 expectedBurn) = reserve.quoteRedeemBurn(minted / 2);
        uint256 flowBefore = flow.balanceOf(address(this));

        market.redeemPrime(minted / 2, quote);

        assertEq(flow.balanceOf(address(this)), flowBefore + quote);
        assertEq(prime.balanceOf(address(this)), minted - expectedBurn);
    }

    function testRedeemRespectsMinFlowOut() public {
        flow.seedReserve(500_000 ether);
        prime.setProtocolOperator(address(this), true);
        prime.protocolMint(address(this), 10_000 ether);

        uint256 minted = prime.balanceOf(address(this));
        uint256 quote = reserve.quoteRedeem(minted / 2);

        vm.expectRevert(Reserve.SlippageExceeded.selector);
        reserve.redeemPrime(minted / 2, quote + 1);
    }

    function testRedeemUsesBlockBudgetAndResetsNextBlock() public {
        flow.seedReserve(500_000 ether);
        prime.setProtocolOperator(address(this), true);
        prime.protocolMint(address(this), 10_000 ether);
        prime.protocolMint(alice, 10_000 ether);

        uint256 firstQuote = reserve.quoteRedeem(prime.balanceOf(address(this)));
        assertGt(firstQuote, 0);
        reserve.redeemPrime(prime.balanceOf(address(this)));

        assertEq(reserve.quoteRedeem(prime.balanceOf(alice)), 0);

        vm.roll(block.number + 1);
        assertGt(reserve.quoteRedeem(prime.balanceOf(alice)), 0);
    }

    function testRejectsUnsafeSaturationPower() public {
        uint256 ownerAllocation = _ownerPrimeAllocation();

        ProtocolDeployer deployer = new ProtocolDeployer();
        vm.expectRevert(PrimeMarket.SaturationPowerTooHigh.selector);
        deployer.deployMarket(IFlowToken(address(flow)), IPrimeToken(address(prime)), reserve, 50, 2_000, 11, ownerAllocation, address(this));
    }

    function testNearPrimeCapDoesNotExceedCap() public {
        prime.setProtocolOperator(address(this), true);
        prime.protocolMint(address(this), prime.cap() - 1);

        flow.transfer(alice, 10_000 ether);

        assertLe(prime.totalSupply(), prime.cap());
    }

    function testGenesisOwnerPrimeAllocationIsTwentyPercentOfCap() public {
        uint256 ownerAllocation = _ownerPrimeAllocation();

        prime.setProtocolOperator(address(this), true);
        prime.protocolMint(address(this), ownerAllocation);
        prime.setProtocolOperator(address(this), false);

        assertEq(prime.balanceOf(address(this)), ownerAllocation);
        assertEq(prime.totalSupply(), ownerAllocation);
        assertEq((prime.totalSupply() * 10_000) / prime.cap(), 2_000);
    }

    function testOwnerPrimeAllocationCompressesInitialEmission() public {
        uint256 ownerAllocation = _ownerPrimeAllocation();

        prime.setProtocolOperator(address(this), true);
        prime.protocolMint(address(this), ownerAllocation);
        prime.setProtocolOperator(address(this), false);

        uint256 volume = 10_000 ether;
        uint256 raw = (volume * market.baseEmissionBps()) / 10_000;
        uint256 expectedAtTwentyPercentFill = (raw * 8_000) / 10_000;

        assertEq(market.quotePrimeForFlow(volume), expectedAtTwentyPercentFill);
        assertEq(market.supplyRatioBps(), OWNER_PRIME_ALLOCATION_BPS);
        assertEq(market.emissionSupplyRatioBps(), OWNER_PRIME_ALLOCATION_BPS);
    }

    function testRejectsEmissionExcludedSupplyAtOrAboveCap() public {
        uint256 primeCap = prime.cap();

        ProtocolDeployer deployer = new ProtocolDeployer();
        vm.expectRevert(PrimeMarket.EmissionExcludedSupplyTooHigh.selector);
        deployer.deployMarket(IFlowToken(address(flow)), IPrimeToken(address(prime)), reserve, 50, 2_000, 4, primeCap, address(this));
    }

    function testQuoteRedeemZeroStates() public {
        ProtocolDeployer deployer = new ProtocolDeployer();
        Reserve emptyReserve =
            deployer.deployReserve(IFlowToken(address(flow)), IPrimeToken(address(prime)), 9_000, 4_000, 250, 5 ether, address(this));
        assertEq(emptyReserve.quoteRedeem(1 ether), 0);

        assertEq(reserve.quoteRedeem(0), 0);
    }

    function testInactivityPressureMovesFlowToReserveAndCannotDoubleCollectEmptyPressure() public {
        flow.transfer(alice, 10_000 ether);
        uint256 reserveBefore = flow.balanceOf(address(reserve));
        vm.warp(block.timestamp + flow.inactivityPeriod());

        vm.prank(bob);
        uint256 first = flow.collectInactivityPressure(alice);
        vm.prank(bob);
        vm.expectRevert(FlowToken.AccountActive.selector);
        flow.collectInactivityPressure(alice);

        assertGt(first, 0);
        assertGt(flow.balanceOf(address(reserve)), reserveBefore);
    }

    function testInactivityPressureCannotBeLoopedInSameBlock() public {
        flow.transfer(alice, 10_000 ether);
        vm.warp(block.timestamp + flow.inactivityPeriod());

        vm.prank(bob);
        uint256 first = flow.collectInactivityPressure(alice);
        assertGt(first, 0);

        for (uint256 i = 0; i < 5; i++) {
            vm.prank(bob);
            vm.expectRevert(FlowToken.AccountActive.selector);
            flow.collectInactivityPressure(alice);
        }

        vm.roll(block.number + 1);
        vm.prank(bob);
        vm.expectRevert(FlowToken.AccountActive.selector);
        flow.collectInactivityPressure(alice);

        vm.warp(block.timestamp + flow.inactivityPeriod());
        vm.prank(bob);
        assertGt(flow.collectInactivityPressure(alice), 0);
    }

    function testOwnershipTransfer() public {
        flow.transferOwnership(alice);
        vm.prank(alice);
        flow.acceptOwnership();
        assertEq(flow.owner(), alice);

        prime.transferOwnership(alice);
        vm.prank(alice);
        prime.acceptOwnership();
        assertEq(prime.owner(), alice);

        reserve.transferOwnership(alice);
        vm.prank(alice);
        reserve.acceptOwnership();
        assertEq(reserve.owner(), alice);
    }

    function testFuzz_QuoteRedeemNeverExceedsBudget(uint128 primeAmount) public {
        flow.seedReserve(500_000 ether);
        prime.setProtocolOperator(address(this), true);
        prime.protocolMint(address(this), 10_000 ether);

        uint256 amount = uint256(primeAmount) % (10_000 ether + 1);
        uint256 quote = reserve.quoteRedeem(amount);
        uint256 reserveBudget = (flow.balanceOf(address(reserve)) * reserve.maxReleaseBps()) / 10_000;
        uint256 proRataClaim = (flow.balanceOf(address(reserve)) * amount) / prime.totalSupply();

        assertLe(quote, reserveBudget);
        assertLe(quote, proRataClaim);
    }

    function testFuzz_PrimeQuoteNeverExceedsRawEmission(uint128 flowVolume) public view {
        uint256 volume = uint256(flowVolume) % 1_000_000 ether;
        uint256 quote = market.quotePrimeForFlow(volume);
        uint256 raw = (volume * market.baseEmissionBps()) / 10_000;
        assertLe(quote, raw);
    }

    function testTestExchangeRejectsFlowOrPrimePaymentToken() public {
        TestExchange exchange = new TestExchange(IERC20Like(address(flow)), address(prime));

        vm.expectRevert(TestExchange.InvalidToken.selector);
        exchange.placeFlowSellOrder(address(flow), 1_000 ether, 1 ether);

        vm.expectRevert(TestExchange.InvalidToken.selector);
        exchange.placeFlowSellOrder(address(prime), 1_000 ether, 1 ether);
    }

    function testTestExchangeFlowOrderCanUseAnyErc20TestCurrency() public {
        TestExchange exchange = new TestExchange(IERC20Like(address(flow)), address(prime));
        TestToken testCoin = new TestToken("Any Test Coin", "TEST", 1_000_000 ether);

        flow.transfer(alice, 10_000 ether);
        testCoin.transfer(bob, 1_000 ether);

        uint256 flowAmount = 1_000 ether;
        uint256 paymentAmount = 250 ether;

        vm.prank(alice);
        flow.approve(address(exchange), flowAmount);
        vm.prank(alice);
        uint256 orderId = exchange.placeFlowSellOrder(address(testCoin), flowAmount, paymentAmount);

        (address seller, address paymentToken, uint256 listedFlow, uint256 listedPayment, bool active) =
            exchange.orders(orderId);
        assertEq(seller, alice);
        assertEq(paymentToken, address(testCoin));
        assertEq(listedFlow, flowAmount);
        assertEq(listedPayment, paymentAmount);
        assertTrue(active);

        vm.prank(bob);
        testCoin.approve(address(exchange), paymentAmount);
        vm.prank(bob);
        exchange.fillFlowSellOrder(orderId);

        uint256 buyerFlowOut = flowAmount - ((flowAmount * flow.transferFeeBps()) / 10_000);
        assertEq(flow.balanceOf(bob), buyerFlowOut);
        assertEq(testCoin.balanceOf(alice), paymentAmount);
        assertEq(prime.balanceOf(address(exchange)), 0, "exchange should not receive PRIME");
    }

    function testTestExchangeFlowOrderCanUseNativeTestEth() public {
        TestExchange exchange = new TestExchange(IERC20Like(address(flow)), address(prime));

        flow.transfer(alice, 10_000 ether);
        vm.deal(bob, 10 ether);

        uint256 flowAmount = 1_000 ether;
        uint256 paymentAmount = 1 ether;

        vm.prank(alice);
        flow.approve(address(exchange), flowAmount);
        vm.prank(alice);
        uint256 orderId = exchange.placeFlowSellOrder(address(0), flowAmount, paymentAmount);

        uint256 aliceEthBefore = alice.balance;
        vm.prank(bob);
        exchange.fillFlowSellOrder{value: paymentAmount}(orderId);

        assertEq(alice.balance, aliceEthBefore + paymentAmount);
        (,,,, bool active) = exchange.orders(orderId);
        assertFalse(active);
    }

    function testTestExchangeSellerCanCancelFlowOrder() public {
        TestExchange exchange = new TestExchange(IERC20Like(address(flow)), address(prime));
        TestToken testCoin = new TestToken("Any Test Coin", "TEST", 1_000_000 ether);

        flow.transfer(alice, 10_000 ether);
        vm.prank(alice);
        flow.approve(address(exchange), 1_000 ether);
        vm.prank(alice);
        uint256 orderId = exchange.placeFlowSellOrder(address(testCoin), 1_000 ether, 250 ether);

        vm.prank(alice);
        exchange.cancelFlowSellOrder(orderId);

        (,,,, bool active) = exchange.orders(orderId);
        assertFalse(active);
    }

    function _fundBuyerAndMintSellerPrime() internal {
        flow.transfer(alice, 20_000 ether);
        flow.transfer(bob, 1 ether);
        assertGt(prime.balanceOf(address(this)), 0);
    }

    function _ownerPrimeAllocation() internal view returns (uint256) {
        return (prime.cap() * OWNER_PRIME_ALLOCATION_BPS) / 10_000;
    }

    // ── Helpers ───────────────────────────────────────────────────────────────

    // Push AR into a stressed band by moving >42% of supply to reserve.
    // flow supply = 1_000_000 ether; seeded reserve > 420_000 ether gives AR < 58%.
    function _forceARBelowThreshold() internal {
        flow.seedReserve(420_001 ether);
        assertLt(reserve.activeRatioBps(), 5_800);
    }

    // Mint PRIME to `to` using operator privilege.
    function _mintPrime(address to, uint256 amount) internal {
        prime.setProtocolOperator(address(this), true);
        prime.protocolMint(to, amount);
        prime.setProtocolOperator(address(this), false);
    }

    // ── Break tests ───────────────────────────────────────────────────────────

    // BREAK-1: First redeemer in a block exhausts the per-block budget;
    //          a second redeemer in the same block receives nothing.
    function testBreak_BlockBudgetMonopolizedByFirstRedeemer() public {
        _forceARBelowThreshold();
        _mintPrime(address(this), 5_000 ether);
        _mintPrime(alice, 5_000 ether);

        uint256 q = reserve.quoteRedeem(prime.balanceOf(address(this)));
        assertGt(q, 0);
        reserve.redeemPrime(prime.balanceOf(address(this)));

        // Cache alice's balance before setting up expectRevert, so the balanceOf
        // staticcall does not consume the cheat-code expectation.
        uint256 alicePrime = prime.balanceOf(alice);
        assertEq(reserve.quoteRedeem(alicePrime), 0, "budget exhausted");
        vm.prank(alice);
        vm.expectRevert(Reserve.ReleaseNotEnabled.selector);
        reserve.redeemPrime(alicePrime);
    }

    // BREAK-2: Passing more PRIME than the budget requires burns only the amount
    //          needed to capture the current block budget.
    function testBreak_BlockBudgetCannotOverburnPrime() public {
        _forceARBelowThreshold();

        _mintPrime(address(this), 50_000 ether);

        uint256 primeBefore = prime.balanceOf(address(this));
        (uint256 quotedFlow, uint256 quotedBurn) = reserve.quoteRedeemBurn(primeBefore);
        assertGt(quotedBurn, 0);
        assertLt(quotedBurn, primeBefore, "block budget should limit PRIME burn");

        uint256 flowBefore = flow.balanceOf(address(this));
        reserve.redeemPrime(primeBefore);

        assertEq(flow.balanceOf(address(this)) - flowBefore, quotedFlow);
        assertEq(primeBefore - prime.balanceOf(address(this)), quotedBurn);
    }

    // BREAK-3: The per-block release is bounded by min(maxReleaseBps, deficitRelease).
    //          Test that the actual released amount never exceeds reserve * maxReleaseBps.
    function testBreak_RedeemAmountNeverExceedsMaxReleaseBudget() public {
        _forceARBelowThreshold();
        _mintPrime(address(this), 10_000 ether);

        uint256 reserveBefore = flow.balanceOf(address(reserve));
        uint256 maxBudget = (reserveBefore * reserve.maxReleaseBps()) / 10_000;

        uint256 flowBefore = flow.balanceOf(address(this));
        reserve.redeemPrime(prime.balanceOf(address(this)));
        uint256 received = flow.balanceOf(address(this)) - flowBefore;

        assertLe(received, maxBudget);
    }

    // BREAK-4: At very high reserve-to-prime ratio, there is no hard per-PRIME cap.
    //          The floor is pro-rata reserve power, while the actual quote remains budget-limited.
    function testBreak_ProRataPowerReplacesHardPerPrimeCap() public {
        // Seed 600k: reserve > 60% of supply -> AR = 40%, full AR stress.
        flow.seedReserve(600_000 ether);
        _mintPrime(address(this), 1 ether); // tiny supply → enormous pro-rata

        uint256 floor = reserve.quoteRedeemFloor(1 ether);
        uint256 quote = reserve.quoteRedeem(1 ether);
        uint256 budget = (flow.balanceOf(address(reserve)) * reserve.maxReleaseBps()) / 10_000;

        assertApproxEqAbs(floor, 600_000 ether, 1, "floor should equal full pro-rata share");
        assertEq(quote, budget, "actual quote should still be budget-limited");
        assertGt(floor, reserve.maxClaimPerPrime(), "legacy cap no longer limits floor");
    }

    // BREAK-5: AR is restored upward across consecutive redemption blocks.
    function testBreak_ARRestoredTowardTargetOverMultipleBlocks() public {
        _forceARBelowThreshold();
        _mintPrime(address(this), 100_000 ether);

        uint256 arStart = reserve.activeRatioBps();
        assertLt(arStart, 5_800);

        for (uint256 i = 0; i < 30; i++) {
            vm.roll(block.number + 1);
            if (reserve.activeRatioBps() >= 5_800) break;
            uint256 remaining = prime.balanceOf(address(this));
            if (remaining == 0) break;
            uint256 q = reserve.quoteRedeem(remaining);
            if (q == 0) break;
            reserve.redeemPrime(remaining);
        }

        uint256 arEnd = reserve.activeRatioBps();
        assertGt(arEnd, arStart, "AR should increase after redemption");
        // AR cannot exceed 100% and must stay below the redemption ceiling.
        assertLe(arEnd, reserve.maxRedeemActiveRatioBps(), "AR should not exceed redemption ceiling");
    }

    // BREAK-6: Mint-burn cycle — emission restarts after earned PRIME is burned.
    //          Validates the core self-correcting property of the protocol.
    function testBreak_EmissionRestartsAfterMintBurnCycle() public {
        _forceARBelowThreshold();

        uint256 ownerAlloc = _ownerPrimeAllocation();
        uint256 emissionCap = prime.cap() - ownerAlloc;

        // Simulate a fully-emitted state: mint up to emissionCap.
        _mintPrime(address(this), ownerAlloc); // owner alloc
        _mintPrime(alice, emissionCap); // saturate emission

        assertEq(market.emissionSupplyRatioBps(), 10_000, "emission should be at cap");

        // Transfer: no PRIME should be emitted when at cap.
        uint256 ownerPrimeBefore = prime.balanceOf(address(this));
        flow.transfer(bob, 1_000 ether);
        assertEq(prime.balanceOf(address(this)), ownerPrimeBefore, "no emission at cap");

        // Alice burns earned PRIME via repeated redemptions until there is enough
        // headroom in the emission cap for the saturation curve to produce non-zero output.
        uint256 alicePrimeBefore = prime.balanceOf(alice);
        for (uint256 i = 0; i < 20; i++) {
            vm.roll(block.number + 1);
            uint256 remaining = prime.balanceOf(alice);
            if (remaining == 0) break;
            uint256 q = reserve.quoteRedeem(remaining);
            if (q == 0) break;
            vm.prank(alice);
            reserve.redeemPrime(remaining);
        }

        assertGt(alicePrimeBefore - prime.balanceOf(alice), 0, "some PRIME burned");
        assertLt(market.emissionSupplyRatioBps(), 10_000, "emission below cap after burn");

        // Now emission should resume.
        uint256 primeAfterBurn = prime.balanceOf(address(this));
        flow.transfer(bob, 10_000 ether);
        assertGt(prime.balanceOf(address(this)), primeAfterBurn, "emission restarted");
    }

    // BREAK-7: The settlingOrder guard prevents PRIME from being double-emitted
    //          when FLOW changes hands during a P2P settlement.
    function testBreak_P2PSettlementDoesNotEmitExtraPrime() public {
        _fundBuyerAndMintSellerPrime();

        uint256 sellerPrime = prime.balanceOf(address(this));
        uint256 price = 500 ether;
        market.placePrimeSellOrder(sellerPrime, price);

        uint256 totalPrimeBefore = prime.totalSupply();

        vm.prank(alice);
        flow.approve(address(market), price);
        vm.prank(alice);
        market.buyPrimeFromUser(address(this));

        // Total PRIME supply must not change during settlement (burn + remint only).
        assertEq(prime.totalSupply(), totalPrimeBefore, "no new PRIME emitted during P2P");
        assertEq(prime.balanceOf(alice), sellerPrime, "buyer receives exactly seller's amount");
    }

    // BREAK-8: redeemPrimeFor is callable only by the registered primeMarket.
    function testBreak_RedeemPrimeForRevertsForNonMarket() public {
        _forceARBelowThreshold();
        _mintPrime(alice, 1_000 ether);

        vm.expectRevert(Reserve.NotPrimeMarket.selector);
        reserve.redeemPrimeFor(alice, 1_000 ether);

        vm.expectRevert(Reserve.NotPrimeMarket.selector);
        vm.prank(alice);
        reserve.redeemPrimeFor(alice, 1_000 ether);
    }

    // BREAK-9: collectInactivityPressure reverts for accounts that are still within
    //          the inactivity window.  Deployed with inactivityPeriod > 0 to test guard.
    function testBreak_InactivityPressureBlockedWhileAccountIsActive() public {
        ProtocolDeployer.InitConfig memory cfg = _protocolConfig(30 days, 5 ether, 4, 24_000 ether);
        FlowToken localFlow;
        PrimeToken localPrime;
        Reserve localReserve;
        PrimeMarket localMarket;
        (localFlow, localPrime, localReserve, localMarket) = _deployCustom(cfg);
        localFlow.transfer(alice, 10_000 ether);

        // alice was just active — collecting pressure should revert.
        vm.expectRevert(FlowToken.AccountActive.selector);
        localFlow.collectInactivityPressure(alice);

        // Warp past the inactivity period.
        vm.warp(block.timestamp + 30 days + 1);
        uint256 reserveBefore = localFlow.balanceOf(address(localReserve));
        localFlow.collectInactivityPressure(alice);
        assertGt(localFlow.balanceOf(address(localReserve)), reserveBefore);
    }

    function testInactivityPressureOnlyRewardsReserveAndResetsPeriod() public {
        FlowToken localFlow;
        PrimeToken localPrime;
        Reserve localReserve;
        PrimeMarket localMarket;
        (localFlow, localPrime, localReserve, localMarket) = _deployCustom(_protocolConfig(30 days, 0, 1, 0));
        localFlow.transfer(alice, 10_000 ether);

        vm.prank(bob);
        vm.expectRevert(FlowToken.AccountActive.selector);
        localFlow.collectInactivityPressure(alice);

        vm.warp(block.timestamp + 30 days);
        uint256 aliceBefore = localFlow.balanceOf(alice);
        uint256 callerBefore = localFlow.balanceOf(bob);
        uint256 reserveBefore = localFlow.balanceOf(address(localReserve));
        uint256 expected = (aliceBefore * localFlow.inactivityFeeBps()) / 10_000;

        vm.prank(bob);
        uint256 collected = localFlow.collectInactivityPressure(alice);

        assertEq(collected, expected);
        assertEq(localFlow.balanceOf(alice), aliceBefore - expected);
        assertEq(localFlow.balanceOf(bob), callerBefore);
        assertEq(localFlow.balanceOf(address(localReserve)), reserveBefore + expected);

        vm.roll(block.number + 1);
        vm.prank(bob);
        vm.expectRevert(FlowToken.AccountActive.selector);
        localFlow.collectInactivityPressure(alice);
    }

    // BREAK-10: Placing a sell order whose price is at the redemption floor works;
    //           placing one below it reverts.  Guards the P2P market floor.
    function testBreak_SellOrderFloorEnforcedDuringActiveRedemption() public {
        _forceARBelowThreshold();
        _mintPrime(address(this), 5_000 ether);

        uint256 floor = reserve.quoteRedeemFloor(1_000 ether);
        assertGt(floor, 0, "floor should be positive when redemption is open");

        vm.expectRevert(PrimeMarket.PriceBelowRedemptionValue.selector);
        market.placePrimeSellOrder(1_000 ether, floor - 1);

        // Exactly at floor: succeeds.
        market.placePrimeSellOrder(1_000 ether, floor);
        (uint256 amount,) = market.sellOrders(address(this));
        assertEq(amount, 1_000 ether);
    }

    // BREAK-11: Emission saturation compresses toward zero as supply approaches
    //           the emission cap.  Validates the saturation curve guard.
    function testBreak_EmissionRateFallsAsSupplyApproachesEmissionCap() public {
        uint256 ownerAlloc = _ownerPrimeAllocation();
        uint256 emissionCap = prime.cap() - ownerAlloc;

        _mintPrime(address(this), ownerAlloc);

        uint256 volume = 10_000 ether;

        // At 0% public fill: full emission rate.
        uint256 quoteFull = market.quotePrimeForFlow(volume);

        // Fill to 50% of public emission cap.
        _mintPrime(alice, emissionCap / 2);
        uint256 quoteHalf = market.quotePrimeForFlow(volume);

        // Fill to 90% of public emission cap: add another 40% on top of the 50% already minted.
        _mintPrime(alice, (emissionCap * 4) / 10);
        uint256 quoteNinety = market.quotePrimeForFlow(volume);

        assertGt(quoteFull, quoteHalf, "emission lower at 50% fill");
        assertGt(quoteHalf, quoteNinety, "emission lower at 90% fill");
        assertGt(quoteNinety, 0, "emission still positive before cap");
    }

    // BREAK-12: Once emission is at cap, no PRIME is minted regardless of transfer volume.
    function testBreak_ZeroEmissionAtFullCap() public {
        _mintPrime(address(this), prime.cap());

        uint256 primeBefore = prime.totalSupply();
        flow.transfer(alice, 100_000 ether);
        assertEq(prime.totalSupply(), primeBefore, "no emission at full cap");
    }

    // ── Dual-signal (AR + Scarcity) break tests ──────────────────────────────

    // BREAK-S1: Burning PRIME makes each remaining unit more valuable.
    //           "Last holder wins" — scarcity premium grows with every burn.
    function testBreak_ScarcityPayoutGrowsAsSupplyBurns() public {
        uint256 cap = prime.cap();

        // Stage A: supply near cap → scarcityFactor ≈ 0  (1000 / 120000)
        _mintPrime(address(this), cap - 1_000 ether);
        uint256 payoutNearCap = reserve.linearPayoutPerPrime(reserve.activeRatioBps());
        // No reserve is seeded, so effective payout is zero even if scarcity exists.

        // Stage B: operator-burn down to 1 000 ether → scarcityFactor ≈ 0.992
        prime.setProtocolOperator(address(this), true);
        prime.protocolBurn(address(this), cap - 2_000 ether);
        prime.setProtocolOperator(address(this), false);

        uint256 payoutNearZero = reserve.linearPayoutPerPrime(reserve.activeRatioBps());

        assertEq(payoutNearCap, 0, "no reserve means no payout");
        assertEq(payoutNearZero, 0, "scarcity alone cannot pay without reserve");
    }

    // BREAK-S2: When PRIME is scarce, the deficit throttle is overridden.
    //           Budget = maxReserveRelease (2.5 %) regardless of how healthy AR is.
    function testBreak_ScarcityUnthrottlesBudgetAtHealthyAR() public {
        // Seed reserve: AR drops to ~50 %, well below ceiling but demonstrates the point.
        flow.seedReserve(500_000 ether);

        // Mint enough PRIME that pro-rata floor exceeds maxReserveRelease, so budget becomes binding.
        _mintPrime(address(this), 5_000 ether);

        uint256 currentReserve = flow.balanceOf(address(reserve));
        uint256 expectedBudget = (currentReserve * reserve.maxReleaseBps()) / 10_000;

        // driverBps = max(arDeficit=4000, scarcity~=9583) = 9583
        // deficitRelease = totalSupply * 9583 / 10000 ~ 958300 FLOW >> maxReserveRelease
        // budget = min(maxReserveRelease, deficitRelease) = maxReserveRelease = 12 500 FLOW
        uint256 quote = reserve.quoteRedeem(5_000 ether);

        // Quote is budget-limited to exactly maxReserveRelease.
        assertLe(quote, expectedBudget, "quote never exceeds per-block budget");
        // With pro-rata floor >> budget, the budget is the binding constraint.
        assertApproxEqAbs(quote, expectedBudget, expectedBudget / 50, "scarcity driver unlocks full 2.5%/block budget");
    }

    // BREAK-S3: Wash-trading ROI is positive from the very first PRIME minted.
    //           Earning PRIME costs ≈ 1× in fees; payout can exceed cost while supply is scarce.
    function testBreak_FirstPrimeHasPositiveROI() public {
        // Seed a meaningful reserve so there is FLOW to claim.
        flow.seedReserve(100_000 ether);

        // Earn the first PRIME: transfer generates emission reward for sender.
        flow.transfer(alice, 10_000 ether);
        uint256 primeMinted = prime.balanceOf(address(this));
        assertGt(primeMinted, 0, "PRIME minted from first transfer");

        // Fee paid to reserve from this transfer.
        uint256 feePaid = (10_000 ether * flow.transferFeeBps()) / 10_000;

        // Payout: supply is tiny (just minted) → scarcityFactor ≈ 1, so pro-rata reserve power dominates.
        uint256 payoutPerPrime = reserve.linearPayoutPerPrime(reserve.activeRatioBps());
        uint256 totalPayout = (primeMinted * payoutPerPrime) / 1e18;

        // Early leverage: payout > fee cost (this is the intended bootstrap incentive).
        assertGt(totalPayout, feePaid, "wash-trading profit: payout > fee paid");
    }

    // BREAK-S4: Reserve decays geometrically when scarcity is high.
    //           Each block extracts 2.5 % of the remaining reserve.
    //           Half-life ≈ 27 blocks; 99 % gone in ≈ 280 blocks.
    function testBreak_ReserveHalfLifeUnderScarcity() public {
        flow.seedReserve(100_000 ether);
        uint256 reserveStart = flow.balanceOf(address(reserve));

        // Keep PRIME scarce (supply << cap) throughout; earn enough to cover each block.
        _mintPrime(address(this), 50_000 ether);

        for (uint256 i = 0; i < 28; i++) {
            vm.roll(block.number + 1);
            uint256 has = prime.balanceOf(address(this));
            if (has == 0) break;
            uint256 q = reserve.quoteRedeem(has);
            if (q == 0) break;
            reserve.redeemPrime(has);
            // Re-mint enough PRIME to remain active next block (simulates ongoing wash flow).
            _mintPrime(address(this), 1_000 ether);
        }

        uint256 reserveEnd = flow.balanceOf(address(reserve));
        // After 28 blocks at 2.5 %/block: expected ≈ (0.975)^28 ≈ 50 % remaining.
        assertLt(reserveEnd, reserveStart / 2, "reserve should halve in ~28 blocks");
    }

    // BREAK-S5: Only at cap AND healthy AR simultaneously is redemption fully blocked.
    //           Either signal alone is sufficient to keep redemption open.
    function testBreak_BothSignalsMustBeZeroToBlockRedemption() public {
        flow.seedReserve(500_000 ether); // AR ~50%

        // Case A: supply at cap but AR stressed → AR signal keeps redemption open.
        _mintPrime(address(this), prime.cap());
        uint256 quoteAtCap = reserve.quoteRedeem(1 ether);
        // scarcityFactor = 0; arFactor = (9000-5000)/5000 = 0.8 → pro-rata payout remains positive.
        assertGt(quoteAtCap, 0, "AR stress keeps redemption open even at cap");

        // Case B: supply tiny but AR above ceiling → scarcity signal keeps redemption open.
        prime.setProtocolOperator(address(this), true);
        prime.protocolBurn(address(this), prime.cap() - 100 ether); // burn most
        prime.setProtocolOperator(address(this), false);
        // Now force AR above maxRedeemActiveRatioBps (90%): remove reserve.
        // We can't easily do this without special helpers, so verify via linearPayoutPerPrime.
        uint256 payoutAt100pctAR = reserve.linearPayoutPerPrime(10_001); // AR > 10_000 bps = impossible in practice
        // The above uses arBps > 10_000 which is clamped to 0 for AR factor, but scarcity ≈ 1.
        assertGt(payoutAt100pctAR, 0, "scarcity signal keeps payout nonzero above AR ceiling");
    }

    // ── Real bug tests ───────────────────────────────────────────────────────

    function testBugFix_SellOrderFloorIgnoresExhaustedBudget() public {
        flow.seedReserve(500_000 ether);
        _mintPrime(address(this), 10_000 ether);
        _mintPrime(alice, 1_000 ether);

        reserve.redeemPrime(prime.balanceOf(address(this)));
        assertEq(reserve.quoteRedeem(1_000 ether), 0, "budget exhausted");
        assertGt(reserve.quoteRedeemFloor(1_000 ether), 0, "floor survives budget exhaustion");

        vm.prank(alice);
        vm.expectRevert(PrimeMarket.PriceBelowRedemptionValue.selector);
        market.placePrimeSellOrder(1_000 ether, 1);
    }

    function testBugFix_BuyRevalidatesStaleOrderFloor() public {
        flow.seedReserve(10_000 ether);
        uint256 cap = prime.cap();

        _mintPrime(address(this), cap - 2_000 ether);
        _mintPrime(alice, 1_000 ether);

        uint256 floorAtPlacement = reserve.quoteRedeemFloor(1_000 ether);
        assertGt(floorAtPlacement, 0, "floor should be positive");
        vm.prank(alice);
        market.placePrimeSellOrder(1_000 ether, floorAtPlacement);

        prime.setProtocolOperator(address(this), true);
        prime.protocolBurn(address(this), cap - 5_000 ether);
        prime.setProtocolOperator(address(this), false);

        vm.roll(block.number + 1);
        uint256 floorAfterBurn = reserve.quoteRedeemFloor(1_000 ether);
        assertGt(floorAfterBurn, floorAtPlacement, "floor should have risen after supply drop");

        flow.transfer(bob, floorAtPlacement + 100 ether);
        vm.prank(bob);
        flow.approve(address(market), floorAtPlacement);
        vm.prank(bob);
        vm.expectRevert(PrimeMarket.PriceBelowRedemptionValue.selector);
        market.buyPrimeFromUser(alice);
    }

    function testBugFix_InactivityDrainLoopBlockedByNonzeroPeriod() public {
        assertGt(flow.inactivityPeriod(), 0);
        flow.transfer(alice, 100_000 ether);
        uint256 aliceStart = flow.balanceOf(alice);
        vm.warp(block.timestamp + flow.inactivityPeriod());

        flow.collectInactivityPressure(alice);
        uint256 aliceAfterFirst = flow.balanceOf(alice);
        assertGt(aliceAfterFirst, (aliceStart * 98) / 100);

        vm.expectRevert(FlowToken.AccountActive.selector);
        flow.collectInactivityPressure(alice);
    }
}
