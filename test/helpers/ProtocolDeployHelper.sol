// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {FlowToken} from "../../src/FlowToken.sol";
import {PrimeToken} from "../../src/PrimeToken.sol";
import {Reserve} from "../../src/Reserve.sol";
import {PrimeMarket} from "../../src/PrimeMarket.sol";
import {ProtocolDeployer} from "./ProtocolDeployer.sol";
import {ProtocolWiring} from "./ProtocolWiring.sol";

abstract contract ProtocolDeployHelper is Test {
    function _protocolConfig(
        uint256 inactivityPeriod,
        uint256 maxClaimPerPrime,
        uint256 saturationPower,
        uint256 emissionExcludedSupply
    ) internal view returns (ProtocolDeployer.InitConfig memory cfg) {
        cfg.flowMaxSupply = 1_000_000 ether;
        cfg.transferFeeBps = 10;
        cfg.inactivityPeriod = inactivityPeriod;
        cfg.inactivityFeeBps = 100;
        cfg.primeCap = 120_000 ether;
        cfg.maxRedeemActiveRatioBps = 9_000;
        cfg.minRedeemActiveRatioBps = 4_000;
        cfg.maxReleaseBps = 250;
        cfg.maxClaimPerPrime = maxClaimPerPrime;
        cfg.baseEmissionBps = 50;
        cfg.circulationRewardBps = 2_000;
        cfg.saturationPower = saturationPower;
        cfg.emissionExcludedSupply = emissionExcludedSupply;
        cfg.owner = address(this);
    }

    function _deployProtocol(
        uint256 inactivityPeriod,
        uint256 maxClaimPerPrime,
        uint256 saturationPower,
        uint256 emissionExcludedSupply
    ) internal returns (FlowToken flow, PrimeToken prime, Reserve reserve, PrimeMarket market) {
        return _deployCustom(_protocolConfig(inactivityPeriod, maxClaimPerPrime, saturationPower, emissionExcludedSupply));
    }

    function _deployCustom(ProtocolDeployer.InitConfig memory cfg)
        internal
        returns (FlowToken flow, PrimeToken prime, Reserve reserve, PrimeMarket market)
    {
        ProtocolDeployer deployer = new ProtocolDeployer();
        ProtocolDeployer.Deployment memory d = deployer.deploy(cfg);
        vm.prank(cfg.owner);
        ProtocolWiring.wire(d);
        return (d.flow, d.prime, d.reserve, d.market);
    }
}
