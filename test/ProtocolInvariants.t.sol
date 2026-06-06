// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {StdInvariant} from "forge-std/StdInvariant.sol";
import {Test} from "forge-std/Test.sol";
import {FlowToken} from "../src/FlowToken.sol";
import {PrimeToken} from "../src/PrimeToken.sol";
import {Reserve} from "../src/Reserve.sol";
import {PrimeMarket} from "../src/PrimeMarket.sol";
import {IFlowToken} from "../src/interfaces/IFlowToken.sol";
import {IPrimeToken} from "../src/interfaces/IPrimeToken.sol";
import {ProtocolDeployer} from "./helpers/ProtocolDeployer.sol";
import {ProtocolDeployHelper} from "./helpers/ProtocolDeployHelper.sol";

contract SolidusHandler is Test {
    FlowToken public immutable flow;
    PrimeToken public immutable prime;
    Reserve public immutable reserve;
    PrimeMarket public immutable market;

    address[] internal actors;

    uint256 public successfulTransfers;
    uint256 public successfulRedeems;
    uint256 public successfulCollections;
    uint256 public successfulMarketBuys;

    constructor(FlowToken flow_, PrimeToken prime_, Reserve reserve_, PrimeMarket market_, address[] memory actors_) {
        flow = flow_;
        prime = prime_;
        reserve = reserve_;
        market = market_;
        actors = actors_;
    }

    function transferFlow(uint256 fromSeed, uint256 toSeed, uint256 amountSeed) external {
        address from = _actor(fromSeed);
        address to = _actor(toSeed);
        if (from == to) return;

        uint256 balance = flow.balanceOf(from);
        if (balance == 0) return;
        uint256 amount = bound(amountSeed, 1, balance);

        uint256 reserveBefore = flow.balanceOf(address(reserve));
        uint256 activeBefore = flow.activeSupply();
        uint256 primeBefore = prime.totalSupply();

        vm.prank(from);
        flow.transfer(to, amount);

        uint256 fee = (amount * flow.transferFeeBps()) / 10_000;
        uint256 minted = prime.totalSupply() - primeBefore;
        assertEq(flow.balanceOf(address(reserve)) - reserveBefore, fee, "transfer reserve delta");
        assertEq(activeBefore - flow.activeSupply(), fee, "transfer active delta");
        if (minted > 0) assertGt(fee, 0, "circulation PRIME requires FLOW fee");
        successfulTransfers++;
    }

    function redeemPrime(uint256 actorSeed, uint256 amountSeed) external {
        address actor = _actor(actorSeed);
        uint256 balance = prime.balanceOf(actor);
        if (balance == 0) return;

        uint256 amount = bound(amountSeed, 1, balance);
        vm.roll(block.number + 1);
        (uint256 quote, uint256 burn) = reserve.quoteRedeemBurn(amount);
        if (quote == 0 || burn == 0) return;

        uint256 reserveBefore = flow.balanceOf(address(reserve));
        uint256 activeBefore = flow.activeSupply();
        uint256 primeBefore = prime.balanceOf(actor);

        vm.prank(actor);
        uint256 released = reserve.redeemPrime(amount);

        assertEq(released, quote, "redeem quote mismatch");
        assertEq(reserveBefore - flow.balanceOf(address(reserve)), released, "redeem reserve delta");
        assertEq(flow.activeSupply() - activeBefore, released, "redeem active delta");
        assertEq(primeBefore - prime.balanceOf(actor), burn, "redeem PRIME burn");
        successfulRedeems++;
    }

    function collectInactivity(uint256 accountSeed, uint256 callerSeed) external {
        address account = _actor(accountSeed);
        address caller = _actor(callerSeed);
        vm.warp(block.timestamp + flow.inactivityPeriod() + 1);

        uint256 accountBefore = flow.balanceOf(account);
        uint256 callerBefore = flow.balanceOf(caller);
        uint256 reserveBefore = flow.balanceOf(address(reserve));

        vm.prank(caller);
        uint256 collected = flow.collectInactivityPressure(account);

        assertEq(collected, (accountBefore * flow.inactivityFeeBps()) / 10_000, "inactivity amount");
        assertEq(flow.balanceOf(address(reserve)) - reserveBefore, collected, "inactivity reserve delta");
        if (caller != account) assertEq(flow.balanceOf(caller), callerBefore, "caller must not be rewarded");
        successfulCollections++;
    }

    function placePrimeOrder(uint256 sellerSeed, uint256 amountSeed, uint256 premiumSeed) external {
        address seller = _actor(sellerSeed);
        uint256 balance = prime.balanceOf(seller);
        if (balance == 0) return;

        uint256 amount = bound(amountSeed, 1, balance);
        uint256 floor = reserve.quoteRedeemFloor(amount);
        uint256 premium = bound(premiumSeed, 1, 1_000 ether);

        vm.prank(seller);
        market.placePrimeSellOrder(amount, floor + premium);
    }

    function cancelPrimeOrder(uint256 sellerSeed) external {
        address seller = _actor(sellerSeed);
        if (market.activeOrderIdOf(seller) == 0) return;
        vm.prank(seller);
        market.cancelPrimeSellOrder();
    }

    function buyPrimeOrder(uint256 sellerSeed, uint256 buyerSeed) external {
        address seller = _actor(sellerSeed);
        address buyer = _actor(buyerSeed);
        if (seller == buyer) return;

        (uint256 amount, uint256 price) = market.sellOrders(seller);
        if (amount == 0 || price == 0 || flow.balanceOf(buyer) < price || prime.balanceOf(seller) < amount) return;
        if (price < reserve.quoteRedeemFloor(amount)) return;

        uint256 supplyBefore = prime.totalSupply();
        uint256 sellerPrimeBefore = prime.balanceOf(seller);
        uint256 buyerPrimeBefore = prime.balanceOf(buyer);
        uint256 reserveBefore = flow.balanceOf(address(reserve));

        vm.prank(buyer);
        flow.approve(address(market), price);
        vm.prank(buyer);
        market.buyPrimeFromUser(seller);

        uint256 fee = (price * flow.transferFeeBps()) / 10_000;
        assertEq(prime.totalSupply(), supplyBefore, "market cannot change PRIME supply");
        assertEq(sellerPrimeBefore - prime.balanceOf(seller), amount, "seller PRIME delta");
        assertEq(prime.balanceOf(buyer) - buyerPrimeBefore, amount, "buyer PRIME delta");
        assertEq(flow.balanceOf(address(reserve)) - reserveBefore, fee, "market FLOW fee");
        assertEq(market.activeOrderIdOf(seller), 0, "filled order remains active");
        successfulMarketBuys++;
    }

    function _actor(uint256 seed) internal view returns (address) {
        return actors[seed % actors.length];
    }
}

contract ProtocolInvariantTest is StdInvariant, Test, ProtocolDeployHelper {
    FlowToken internal flow;
    PrimeToken internal prime;
    Reserve internal reserve;
    PrimeMarket internal market;
    SolidusHandler internal handler;

    uint256 internal constant FLOW_SUPPLY = 1_000_000 ether;

    function setUp() public {
        ProtocolDeployer.InitConfig memory cfg = _protocolConfig(30 days, 0, 1, 0);
        cfg.flowMaxSupply = FLOW_SUPPLY;
        (flow, prime, reserve, market) = _deployCustom(cfg);

        prime.setProtocolOperator(address(this), true);
        prime.protocolMint(address(this), 24_000 ether);
        prime.setProtocolOperator(address(this), false);
        flow.seedReserve(500_000 ether);

        address[] memory actors = new address[](4);
        actors[0] = address(0xA11CE);
        actors[1] = address(0xB0B);
        actors[2] = address(0xCA11);
        actors[3] = address(0xD00D);
        for (uint256 i = 0; i < actors.length; i++) {
            flow.transfer(actors[i], 100_000 ether);
        }

        handler = new SolidusHandler(flow, prime, reserve, market, actors);
        targetContract(address(handler));
    }

    function invariant_FlowSupplyIsConstantAndFullyAccountedFor() public view {
        assertEq(flow.totalSupply(), FLOW_SUPPLY);
        assertEq(flow.activeSupply() + flow.balanceOf(address(reserve)), FLOW_SUPPLY);
    }

    function invariant_PrimeSupplyNeverExceedsCap() public view {
        assertLe(prime.totalSupply(), prime.cap());
    }

    function invariant_ReserveCannotOwnPrime() public view {
        assertEq(prime.balanceOf(address(reserve)), 0);
    }

    function invariant_OnlyConfiguredContractsRemainPrimeOperators() public view {
        assertTrue(prime.protocolOperators(address(market)));
        assertTrue(prime.protocolOperators(address(reserve)));
        assertFalse(prime.protocolOperators(address(handler)));
    }
}

contract ProtocolPropertyTest is Test, ProtocolDeployHelper {
    FlowToken internal flow;
    PrimeToken internal prime;
    Reserve internal reserve;
    PrimeMarket internal market;

    address internal alice = address(0xA11CE);
    address internal bob = address(0xB0B);

    function setUp() public {
        (flow, prime, reserve, market) = _deployProtocol(30 days, 0, 1, 0);
    }

    function testFuzz_CirculationPrimeRequiresFlowLeavingActiveSupply(uint128 seed) public {
        uint256 amount = bound(uint256(seed), 1, 1_000_000 ether);
        uint256 activeBefore = flow.activeSupply();
        uint256 reserveBefore = flow.balanceOf(address(reserve));
        uint256 primeBefore = prime.totalSupply();

        flow.transfer(alice, amount);

        uint256 fee = (amount * flow.transferFeeBps()) / 10_000;
        uint256 minted = prime.totalSupply() - primeBefore;
        assertEq(activeBefore - flow.activeSupply(), fee);
        assertEq(flow.balanceOf(address(reserve)) - reserveBefore, fee);
        if (minted > 0) assertGt(fee, 0);
    }

    function testFuzz_SaturationNeverIncreasesEmission(uint128 lowerSeed, uint128 addedSeed, uint128 volumeSeed)
        public
    {
        uint256 lowerSupply = bound(uint256(lowerSeed), 0, prime.cap() - 2);
        uint256 addedSupply = bound(uint256(addedSeed), 1, prime.cap() - lowerSupply);
        uint256 volume = bound(uint256(volumeSeed), 1, 1_000_000 ether);

        _mintPrime(address(this), lowerSupply);
        uint256 lowerQuote = market.quotePrimeForFlow(volume);
        _mintPrime(address(this), addedSupply);
        uint256 higherQuote = market.quotePrimeForFlow(volume);

        assertLe(higherQuote, lowerQuote);
    }

    function testRedeemBurnsPrimeMovesReserveToActiveAndCannotExceedReserve() public {
        flow.seedReserve(500_000 ether);
        _mintPrime(alice, 10_000 ether);
        vm.roll(block.number + 1);

        uint256 reserveBefore = flow.balanceOf(address(reserve));
        uint256 activeBefore = flow.activeSupply();
        uint256 primeBefore = prime.balanceOf(alice);
        (uint256 quote, uint256 burn) = reserve.quoteRedeemBurn(primeBefore);

        vm.prank(alice);
        uint256 released = reserve.redeemPrime(primeBefore);

        assertEq(released, quote);
        assertLe(released, reserveBefore);
        assertEq(reserveBefore - flow.balanceOf(address(reserve)), released);
        assertEq(flow.activeSupply() - activeBefore, released);
        assertEq(primeBefore - prime.balanceOf(alice), burn);
        assertGt(burn, 0);
    }

    function testInactivityCannotBeCollectedEarlyOrTwiceAndCallerGetsNothing() public {
        flow.transfer(alice, 10_000 ether);

        vm.expectRevert(FlowToken.AccountActive.selector);
        flow.collectInactivityPressure(alice);

        vm.warp(block.timestamp + 30 days + 1);
        uint256 bobBefore = flow.balanceOf(bob);
        uint256 reserveBefore = flow.balanceOf(address(reserve));
        uint256 aliceBefore = flow.balanceOf(alice);

        vm.prank(bob);
        uint256 collected = flow.collectInactivityPressure(alice);

        assertEq(flow.balanceOf(bob), bobBefore);
        assertEq(flow.balanceOf(address(reserve)) - reserveBefore, collected);
        assertEq(aliceBefore - flow.balanceOf(alice), collected);

        vm.prank(bob);
        vm.expectRevert(FlowToken.AccountActive.selector);
        flow.collectInactivityPressure(alice);
    }

    function testMarketOrderCannotFillTwiceOrMoveMorePrimeThanListed() public {
        flow.transfer(alice, 20_000 ether);
        flow.transfer(bob, 20_000 ether);
        uint256 listed = prime.balanceOf(address(this));
        market.placePrimeSellOrder(listed, 1_000 ether);

        vm.prank(alice);
        flow.approve(address(market), 1_000 ether);
        vm.prank(alice);
        market.buyPrimeFromUser(address(this));

        assertEq(prime.balanceOf(alice), listed);
        (,,, bool active) = market.orders(1);
        assertFalse(active);

        vm.prank(bob);
        vm.expectRevert(PrimeMarket.InvalidOrder.selector);
        market.buyPrimeFromUser(address(this));
    }

    function testSeedReserveIsExplicitExceptionToFeeAndInactivityOnlyRule() public {
        uint256 reserveBefore = flow.balanceOf(address(reserve));
        uint256 primeBefore = prime.totalSupply();
        flow.seedReserve(100_000 ether);

        assertEq(flow.balanceOf(address(reserve)) - reserveBefore, 100_000 ether);
        assertEq(prime.totalSupply(), primeBefore);
    }

    function testPrimeMarketSettlementIsExplicitExceptionToMintRequiresNewReserveFlow() public {
        flow.transfer(alice, 20_000 ether);
        uint256 listed = prime.balanceOf(address(this));
        market.placePrimeSellOrder(listed, 1_000 ether);
        uint256 supplyBefore = prime.totalSupply();

        vm.prank(alice);
        flow.approve(address(market), 1_000 ether);
        vm.prank(alice);
        market.buyPrimeFromUser(address(this));

        assertEq(prime.totalSupply(), supplyBefore, "settlement burns then remints equal PRIME");
        assertEq(prime.balanceOf(alice), listed);
    }

    function _mintPrime(address to, uint256 amount) internal {
        prime.setProtocolOperator(address(this), true);
        prime.protocolMint(to, amount);
        prime.setProtocolOperator(address(this), false);
    }
}
