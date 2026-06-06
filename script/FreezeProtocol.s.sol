// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {FlowToken} from "../src/FlowToken.sol";
import {PrimeToken} from "../src/PrimeToken.sol";
import {Reserve} from "../src/Reserve.sol";
import {PrimeMarket} from "../src/PrimeMarket.sol";

/// @notice Post-audit transition for an EOA-owned deployment.
/// @dev After multisig transfer, execute all four freeze calls atomically through a Safe batch instead.
contract FreezeProtocol is Script {
    function run() external {
        address flowProxy = vm.envAddress("FLOW_ADDRESS");
        address primeProxy = vm.envAddress("PRIME_ADDRESS");
        address reserveProxy = vm.envAddress("RESERVE_ADDRESS");
        address marketProxy = vm.envAddress("MARKET_ADDRESS");

        vm.startBroadcast();

        FlowToken(flowProxy).freezeProtocol();
        PrimeToken(primeProxy).freezeProtocol();
        Reserve(reserveProxy).freezeProtocol();
        PrimeMarket(marketProxy).freezeProtocol();

        vm.stopBroadcast();

        require(FlowToken(flowProxy).protocolFrozen(), "FLOW freeze failed");
        require(PrimeToken(primeProxy).protocolFrozen(), "PRIME freeze failed");
        require(Reserve(reserveProxy).protocolFrozen(), "Reserve freeze failed");
        require(PrimeMarket(marketProxy).protocolFrozen(), "PrimeMarket freeze failed");
    }
}
