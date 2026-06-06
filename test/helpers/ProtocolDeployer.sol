// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {FlowToken} from "../../src/FlowToken.sol";
import {PrimeToken} from "../../src/PrimeToken.sol";
import {Reserve} from "../../src/Reserve.sol";
import {PrimeMarket} from "../../src/PrimeMarket.sol";
import {IFlowToken} from "../../src/interfaces/IFlowToken.sol";
import {IPrimeToken} from "../../src/interfaces/IPrimeToken.sol";

/// @notice Deploys the four core protocol contracts behind ERC-1967 proxies.
contract ProtocolDeployer {
    struct InitConfig {
        uint256 flowMaxSupply;
        uint256 transferFeeBps;
        uint256 inactivityPeriod;
        uint256 inactivityFeeBps;
        uint256 primeCap;
        uint256 maxRedeemActiveRatioBps;
        uint256 minRedeemActiveRatioBps;
        uint256 maxReleaseBps;
        uint256 maxClaimPerPrime;
        uint256 baseEmissionBps;
        uint256 circulationRewardBps;
        uint256 saturationPower;
        uint256 emissionExcludedSupply;
        address owner;
    }

    struct Deployment {
        FlowToken flow;
        PrimeToken prime;
        Reserve reserve;
        PrimeMarket market;
    }

    function deploy(InitConfig memory cfg) public returns (Deployment memory d) {
        address owner = cfg.owner == address(0) ? msg.sender : cfg.owner;

        FlowToken flowImpl = new FlowToken();
        d.flow = FlowToken(
            address(
                new ERC1967Proxy(
                    address(flowImpl),
                    abi.encodeCall(
                        FlowToken.initialize,
                        (cfg.flowMaxSupply, cfg.transferFeeBps, cfg.inactivityPeriod, cfg.inactivityFeeBps, owner)
                    )
                )
            )
        );

        PrimeToken primeImpl = new PrimeToken();
        d.prime = PrimeToken(
            address(
                new ERC1967Proxy(address(primeImpl), abi.encodeCall(PrimeToken.initialize, (cfg.primeCap, owner)))
            )
        );

        Reserve reserveImpl = new Reserve();
        d.reserve = Reserve(
            address(
                new ERC1967Proxy(
                    address(reserveImpl),
                    abi.encodeCall(
                        Reserve.initialize,
                        (
                            IFlowToken(address(d.flow)),
                            IPrimeToken(address(d.prime)),
                            cfg.maxRedeemActiveRatioBps,
                            cfg.minRedeemActiveRatioBps,
                            cfg.maxReleaseBps,
                            cfg.maxClaimPerPrime,
                            owner
                        )
                    )
                )
            )
        );

        PrimeMarket marketImpl = new PrimeMarket();
        d.market = PrimeMarket(
            address(
                new ERC1967Proxy(
                    address(marketImpl),
                    abi.encodeCall(
                        PrimeMarket.initialize,
                        (
                            IFlowToken(address(d.flow)),
                            IPrimeToken(address(d.prime)),
                            d.reserve,
                            cfg.baseEmissionBps,
                            cfg.circulationRewardBps,
                            cfg.saturationPower,
                            cfg.emissionExcludedSupply,
                            owner
                        )
                    )
                )
            )
        );
    }

    function deployReserve(
        IFlowToken flow,
        IPrimeToken prime,
        uint256 maxRedeemActiveRatioBps,
        uint256 minRedeemActiveRatioBps,
        uint256 maxReleaseBps,
        uint256 maxClaimPerPrime,
        address owner
    ) public returns (Reserve) {
        Reserve impl = new Reserve();
        return Reserve(
            address(
                new ERC1967Proxy(
                    address(impl),
                    abi.encodeCall(
                        Reserve.initialize,
                        (flow, prime, maxRedeemActiveRatioBps, minRedeemActiveRatioBps, maxReleaseBps, maxClaimPerPrime, owner)
                    )
                )
            )
        );
    }

    function deployMarket(
        IFlowToken flow,
        IPrimeToken prime,
        Reserve reserve,
        uint256 baseEmissionBps,
        uint256 circulationRewardBps,
        uint256 saturationPower,
        uint256 emissionExcludedSupply,
        address owner
    ) public returns (PrimeMarket) {
        PrimeMarket impl = new PrimeMarket();
        return PrimeMarket(
            address(
                new ERC1967Proxy(
                    address(impl),
                    abi.encodeCall(
                        PrimeMarket.initialize,
                        (
                            flow,
                            prime,
                            reserve,
                            baseEmissionBps,
                            circulationRewardBps,
                            saturationPower,
                            emissionExcludedSupply,
                            owner
                        )
                    )
                )
            )
        );
    }
}
