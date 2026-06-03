// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {TestExchange, IERC20Like} from "../../src/testnet/TestExchange.sol";

contract DeployTestExchange is Script {
    function run() external returns (TestExchange exchange) {
        uint256 deployerKey = vm.envUint("PRIVATE_KEY");
        address flow = vm.envAddress("FLOW_ADDRESS");
        address prime = vm.envAddress("PRIME_ADDRESS");

        vm.startBroadcast(deployerKey);
        exchange = new TestExchange(IERC20Like(flow), prime);
        vm.stopBroadcast();
    }
}
