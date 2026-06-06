// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {FlowToken} from "../src/FlowToken.sol";
import {PrimeToken} from "../src/PrimeToken.sol";
import {Reserve} from "../src/Reserve.sol";
import {PrimeMarket} from "../src/PrimeMarket.sol";

/// @notice Emergency kill switch for an EOA-owned deployment.
///         Set PAUSE=true to pause, PAUSE=false to unpause.
/// @dev After multisig transfer, execute all four calls atomically through a Safe batch instead.
contract PauseProtocol is Script {
    function run() external {
        address flowProxy = vm.envAddress("FLOW_ADDRESS");
        address primeProxy = vm.envAddress("PRIME_ADDRESS");
        address reserveProxy = vm.envAddress("RESERVE_ADDRESS");
        address marketProxy = vm.envAddress("MARKET_ADDRESS");
        bool pause = vm.envBool("PAUSE");

        vm.startBroadcast();

        if (pause) {
            FlowToken(flowProxy).pauseProtocol();
            PrimeToken(primeProxy).pauseProtocol();
            Reserve(reserveProxy).pauseProtocol();
            PrimeMarket(marketProxy).pauseProtocol();
        } else {
            FlowToken(flowProxy).unpauseProtocol();
            PrimeToken(primeProxy).unpauseProtocol();
            Reserve(reserveProxy).unpauseProtocol();
            PrimeMarket(marketProxy).unpauseProtocol();
        }

        vm.stopBroadcast();

        require(FlowToken(flowProxy).protocolPaused() == pause, "FLOW pause state mismatch");
        require(PrimeToken(primeProxy).protocolPaused() == pause, "PRIME pause state mismatch");
        require(Reserve(reserveProxy).protocolPaused() == pause, "Reserve pause state mismatch");
        require(PrimeMarket(marketProxy).protocolPaused() == pause, "PrimeMarket pause state mismatch");
    }
}
