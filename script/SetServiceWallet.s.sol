// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {FlowToken} from "../src/FlowToken.sol";
import {PrimeToken} from "../src/PrimeToken.sol";
import {Script} from "forge-std/Script.sol";

/// @notice Manages fee-free, inactivity-protected service wallets such as the faucet.
/// @dev If FLOW is owned by a Safe, execute setServiceWallet(address,bool) through Safe instead.
contract SetServiceWallet is Script {
    function run() external {
        uint256 ownerKey = vm.envUint("PRIVATE_KEY");
        FlowToken flow = FlowToken(vm.envAddress("FLOW_ADDRESS"));
        PrimeToken prime = PrimeToken(vm.envAddress("PRIME_ADDRESS"));
        address serviceWallet = vm.envAddress("SERVICE_WALLET_ADDRESS");
        uint256 flowAmount = vm.envOr("SERVICE_WALLET_FLOW_AMOUNT", uint256(0));
        address owner = vm.addr(ownerKey);

        require(serviceWallet != address(0), "service wallet is zero");
        require(flow.owner() == owner && prime.owner() == owner, "key is not protocol owner");
        require(!flow.protocolFrozen() && !prime.protocolFrozen(), "protocol is frozen");
        require(!flow.serviceWallets(serviceWallet) && !prime.serviceWallets(serviceWallet), "already service wallet");
        require(prime.balanceOf(serviceWallet) == 0, "service wallet owns PRIME");
        require(flow.balanceOf(owner) >= flowAmount, "insufficient owner FLOW");

        vm.startBroadcast(ownerKey);
        prime.setServiceWallet(serviceWallet, true);
        if (flowAmount > 0) {
            flow.fundServiceWallet(serviceWallet, flowAmount);
        } else {
            flow.setServiceWallet(serviceWallet, true);
        }
        vm.stopBroadcast();

        require(flow.serviceWallets(serviceWallet), "service wallet state mismatch");
        require(prime.serviceWallets(serviceWallet), "PRIME service wallet state mismatch");
    }
}
