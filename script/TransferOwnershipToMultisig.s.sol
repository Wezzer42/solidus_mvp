// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {FlowToken} from "../src/FlowToken.sol";
import {PrimeToken} from "../src/PrimeToken.sol";
import {Reserve} from "../src/Reserve.sol";
import {PrimeMarket} from "../src/PrimeMarket.sol";
import {Script} from "forge-std/Script.sol";

/// @notice Starts the two-step ownership transfer for all privileged Solidus contracts.
/// @dev The multisig must execute acceptOwnership() on each contract after this script runs.
contract TransferOwnershipToMultisig is Script {
    function run() external {
        uint256 deployerKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerKey);
        address multisig = vm.envAddress("MULTISIG_ADDRESS");

        FlowToken flow = FlowToken(vm.envAddress("FLOW_ADDRESS"));
        PrimeToken prime = PrimeToken(vm.envAddress("PRIME_ADDRESS"));
        Reserve reserve = Reserve(vm.envAddress("RESERVE_ADDRESS"));
        PrimeMarket market = PrimeMarket(vm.envAddress("MARKET_ADDRESS"));

        require(multisig != address(0), "multisig is zero");
        require(multisig.code.length != 0, "multisig must be a contract");
        require(flow.owner() == deployer, "deployer is not FLOW owner");
        require(prime.owner() == deployer, "deployer is not PRIME owner");
        require(reserve.owner() == deployer, "deployer is not Reserve owner");
        require(market.owner() == deployer, "deployer is not PrimeMarket owner");

        vm.startBroadcast(deployerKey);
        flow.transferOwnership(multisig);
        prime.transferOwnership(multisig);
        reserve.transferOwnership(multisig);
        market.transferOwnership(multisig);
        vm.stopBroadcast();

        require(flow.pendingOwner() == multisig, "FLOW pending owner mismatch");
        require(prime.pendingOwner() == multisig, "PRIME pending owner mismatch");
        require(reserve.pendingOwner() == multisig, "Reserve pending owner mismatch");
        require(market.pendingOwner() == multisig, "PrimeMarket pending owner mismatch");
    }
}
