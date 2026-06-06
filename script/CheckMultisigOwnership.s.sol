// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {FlowToken} from "../src/FlowToken.sol";
import {PrimeToken} from "../src/PrimeToken.sol";
import {Reserve} from "../src/Reserve.sol";
import {PrimeMarket} from "../src/PrimeMarket.sol";
import {Script} from "forge-std/Script.sol";

/// @notice Verifies that the multisig accepted ownership of all privileged contracts.
contract CheckMultisigOwnership is Script {
    function run() external view {
        address multisig = vm.envAddress("MULTISIG_ADDRESS");

        FlowToken flow = FlowToken(vm.envAddress("FLOW_ADDRESS"));
        PrimeToken prime = PrimeToken(vm.envAddress("PRIME_ADDRESS"));
        Reserve reserve = Reserve(vm.envAddress("RESERVE_ADDRESS"));
        PrimeMarket market = PrimeMarket(vm.envAddress("MARKET_ADDRESS"));

        require(flow.owner() == multisig, "multisig is not FLOW owner");
        require(prime.owner() == multisig, "multisig is not PRIME owner");
        require(reserve.owner() == multisig, "multisig is not Reserve owner");
        require(market.owner() == multisig, "multisig is not PrimeMarket owner");
        require(flow.pendingOwner() == address(0), "FLOW transfer incomplete");
        require(prime.pendingOwner() == address(0), "PRIME transfer incomplete");
        require(reserve.pendingOwner() == address(0), "Reserve transfer incomplete");
        require(market.pendingOwner() == address(0), "PrimeMarket transfer incomplete");
    }
}
