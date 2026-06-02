// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {FlowToken} from "../src/FlowToken.sol";
import {PrimeToken} from "../src/PrimeToken.sol";
import {Reserve} from "../src/Reserve.sol";
import {PrimeMarket} from "../src/PrimeMarket.sol";
import {IFlowToken} from "../src/interfaces/IFlowToken.sol";
import {IPrimeToken} from "../src/interfaces/IPrimeToken.sol";
import {Script} from "forge-std/Script.sol";

contract DeploySolidus is Script {
    struct Deployment {
        FlowToken flow;
        PrimeToken prime;
        Reserve reserve;
        PrimeMarket market;
    }

    function run() external returns (Deployment memory deployment) {
        address deployer = msg.sender;

        vm.startBroadcast();

        uint256 flowSupply = 10_000_000_000 ether;
        uint256 primeCap = 1_200_000_000 ether;
        uint256 ownerPrimeAllocation = primeCap / 5;

        deployment.flow = new FlowToken({
            maxSupply_: flowSupply, transferFeeBps_: 10, inactivityPeriod_: 30 days, inactivityFeeBps_: 100
        });

        deployment.prime = new PrimeToken(primeCap);

        deployment.reserve = new Reserve({
            flow_: IFlowToken(address(deployment.flow)),
            prime_: IPrimeToken(address(deployment.prime)),
            maxRedeemActiveRatioBps_: 9_000,
            minRedeemActiveRatioBps_: 4_000,
            maxReleaseBps_: 250,
            maxClaimPerPrime_: 5 ether
        });

        deployment.market = new PrimeMarket({
            flow_: IFlowToken(address(deployment.flow)),
            prime_: IPrimeToken(address(deployment.prime)),
            reserve_: deployment.reserve,
            baseEmissionBps_: 50,
            circulationRewardBps_: 2_000,
            saturationPower_: 4,
            emissionExcludedSupply_: ownerPrimeAllocation
        });

        deployment.reserve.setPrimeMarket(address(deployment.market));
        deployment.flow.configureProtocol(address(deployment.reserve), address(deployment.market));
        deployment.prime.setProtocolOperator(address(deployment.market), true);
        deployment.prime.setProtocolOperator(address(deployment.reserve), true);
        deployment.prime.setProtocolOperator(deployer, true);
        deployment.prime.protocolMint(deployer, ownerPrimeAllocation);
        deployment.prime.setProtocolOperator(deployer, false);

        // Seed 50% of FLOW supply into reserve to ensure correct price direction:
        // floor starts high and decreases as PRIME is minted (early holders benefit most).
        // Uses seedReserve() which bypasses the transfer fee — no PRIME is emitted.
        deployment.flow.seedReserve(flowSupply / 2);

        vm.stopBroadcast();
    }
}
