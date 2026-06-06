// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {FlowToken} from "../src/FlowToken.sol";
import {PrimeToken} from "../src/PrimeToken.sol";
import {Reserve} from "../src/Reserve.sol";
import {PrimeMarket} from "../src/PrimeMarket.sol";

/// @notice Owner-only UUPS upgrade for an EOA-owned proxy deployment.
///         Set *_ADDRESS env vars to stable proxy addresses; omit *_IMPL to deploy fresh implementations.
/// @dev After multisig transfer, execute upgrades atomically through a Safe batch instead.
contract UpgradeSolidus is Script {
    function run() external {
        address owner = msg.sender;

        address flowProxy = vm.envAddress("FLOW_ADDRESS");
        address primeProxy = vm.envAddress("PRIME_ADDRESS");
        address reserveProxy = vm.envAddress("RESERVE_ADDRESS");
        address marketProxy = vm.envAddress("MARKET_ADDRESS");

        vm.startBroadcast();

        address flowImpl = _flowImplementation();
        address primeImpl = _primeImplementation();
        address reserveImpl = _reserveImplementation();
        address marketImpl = _marketImplementation();

        FlowToken(flowProxy).upgradeToAndCall(flowImpl, "");
        PrimeToken(primeProxy).upgradeToAndCall(primeImpl, "");
        Reserve(reserveProxy).upgradeToAndCall(reserveImpl, "");
        PrimeMarket(marketProxy).upgradeToAndCall(marketImpl, "");

        require(FlowToken(flowProxy).owner() == owner, "flow owner mismatch");
        require(PrimeToken(primeProxy).owner() == owner, "prime owner mismatch");
        require(Reserve(reserveProxy).owner() == owner, "reserve owner mismatch");
        require(PrimeMarket(marketProxy).owner() == owner, "market owner mismatch");

        vm.stopBroadcast();
    }

    function _flowImplementation() internal returns (address) {
        try vm.envAddress("FLOW_IMPL") returns (address configured) {
            return configured;
        } catch {
            return address(new FlowToken());
        }
    }

    function _primeImplementation() internal returns (address) {
        try vm.envAddress("PRIME_IMPL") returns (address configured) {
            return configured;
        } catch {
            return address(new PrimeToken());
        }
    }

    function _reserveImplementation() internal returns (address) {
        try vm.envAddress("RESERVE_IMPL") returns (address configured) {
            return configured;
        } catch {
            return address(new Reserve());
        }
    }

    function _marketImplementation() internal returns (address) {
        try vm.envAddress("MARKET_IMPL") returns (address configured) {
            return configured;
        } catch {
            return address(new PrimeMarket());
        }
    }
}
