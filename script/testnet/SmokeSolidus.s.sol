// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {FlowToken} from "../../src/FlowToken.sol";
import {PrimeToken} from "../../src/PrimeToken.sol";
import {PrimeMarket} from "../../src/PrimeMarket.sol";
import {Reserve} from "../../src/Reserve.sol";

contract SmokeSolidus is Script {
    // ── Deprecated (v1 — no reserve pre-seed, old threshold redemption) ────────
    // address internal constant DEPRECATED_FLOW    = 0x136F24F4dBE9E14960104307Dc11AAab85B4B5C7;
    // address internal constant DEPRECATED_PRIME   = 0xfe27ff725e47ABDa0D2c35c3cbB9538700f6C9f8;
    // address internal constant DEPRECATED_RESERVE = 0xAC86181E356c326467140F2309eeae6c8fA84C03;

    // ── v3 — enumerable PRIME/FLOW market, dual-signal redemption, 50% reserve pre-seed (Base Sepolia)
    address internal constant MAIN_FLOW = 0xBC9c05E0397Ab2C52F08a3F86a13541AC5045F60;
    address internal constant MAIN_PRIME = 0x90a0535cB8Fbe144E4b975E4ba8570760074d374;
    address internal constant MAIN_RESERVE = 0x7501418DbBC6fBB8a7f60BACd07b02C13786bE66;
    address internal constant MAIN_MARKET = 0xBFcA4aBD77c90E355C6e257cb619F5562c4FeD3f;

    address internal constant ALICE = address(0xA11CE);

    function run() external {
        address deployer = vm.envAddress("WALLET");

        vm.startBroadcast(deployer);

        _checkMainOwnership(deployer);
        vm.stopBroadcast();
    }

    function _checkMainOwnership(address deployer) internal {
        FlowToken mainFlow = FlowToken(MAIN_FLOW);
        PrimeToken mainPrime = PrimeToken(MAIN_PRIME);
        Reserve mainReserve = Reserve(MAIN_RESERVE);
        PrimeMarket mainMarket = PrimeMarket(MAIN_MARKET);

        require(mainFlow.owner() == deployer, "main flow owner mismatch");
        require(mainPrime.owner() == deployer, "main prime owner mismatch");
        require(mainReserve.owner() == deployer, "main reserve owner mismatch");
        require(mainMarket.owner() == deployer, "main market owner mismatch");

        mainFlow.transferOwnership(deployer);
        mainFlow.acceptOwnership();
        require(mainFlow.owner() == deployer, "main flow ownership roundtrip failed");

        mainPrime.transferOwnership(deployer);
        mainPrime.acceptOwnership();
        require(mainPrime.owner() == deployer, "main prime ownership roundtrip failed");

        mainReserve.transferOwnership(deployer);
        mainReserve.acceptOwnership();
        require(mainReserve.owner() == deployer, "main reserve ownership roundtrip failed");
        mainMarket.transferOwnership(deployer);
        mainMarket.acceptOwnership();
        require(mainMarket.owner() == deployer, "main market ownership roundtrip failed");
    }
}
