// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {TestExchange, IERC20Like} from "../../src/testnet/TestExchange.sol";
import {TestToken} from "../../src/testnet/TestToken.sol";
import {IFlowToken} from "../../src/interfaces/IFlowToken.sol";

contract DeployTestExchange is Script {
    uint256 internal constant TOKEN_SUPPLY = 1_000_000_000 ether;
    uint256 internal constant EXCHANGE_TOKEN_LIQUIDITY = 500_000_000 ether;
    uint256 internal constant EXCHANGE_FLOW_LIQUIDITY = 500_000_000 ether;

    // 1 FLOW -> 1 test USD, 1 test USD -> 1 FLOW before FLOW transfer fee.
    uint256 internal constant USD_RATE = 1e18;

    // 1 FLOW -> 0.01 test BTC, 0.01 test BTC -> 1 FLOW before FLOW transfer fee.
    uint256 internal constant BTC_PER_FLOW_RATE = 0.01 ether;
    uint256 internal constant FLOW_PER_BTC_RATE = 100 ether;

    function run() external {
        uint256 deployerKey = vm.envUint("PRIVATE_KEY");
        address flow = vm.envAddress("FLOW_ADDRESS");
        address prime = vm.envAddress("PRIME_ADDRESS");

        vm.startBroadcast(deployerKey);

        TestExchange exchange = new TestExchange(IERC20Like(flow), prime);
        TestToken testUsd = new TestToken("Solidus Test USD", "tUSD", TOKEN_SUPPLY);
        TestToken testBtc = new TestToken("Solidus Test BTC", "tBTC", TOKEN_SUPPLY);

        exchange.listAsset(address(testUsd), USD_RATE, USD_RATE);
        exchange.listAsset(address(testBtc), BTC_PER_FLOW_RATE, FLOW_PER_BTC_RATE);

        testUsd.transfer(address(exchange), EXCHANGE_TOKEN_LIQUIDITY);
        testBtc.transfer(address(exchange), EXCHANGE_TOKEN_LIQUIDITY);
        IFlowToken(flow).transfer(address(exchange), EXCHANGE_FLOW_LIQUIDITY);

        vm.stopBroadcast();
    }
}
