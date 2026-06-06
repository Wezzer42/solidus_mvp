// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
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

    function run() external returns (Deployment memory d) {
        uint256 deployerKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerKey);
        address faucet = vm.envOr("FAUCET_ADDRESS", address(0));
        uint256 faucetFlowAmount = vm.envOr("FAUCET_FLOW_AMOUNT", uint256(0));

        uint256 flowSupply = 10_000_000_000 ether;
        uint256 primeCap = 1_200_000_000 ether;
        uint256 ownerPrimeAllocation = primeCap / 5;
        require(faucet == address(0) || faucetFlowAmount <= flowSupply / 2, "faucet amount exceeds active FLOW");

        vm.startBroadcast(deployerKey);

        d.flow = FlowToken(
            address(
                new ERC1967Proxy(
                    address(new FlowToken()), abi.encodeCall(FlowToken.initialize, (flowSupply, 10, 30 days, 100, deployer))
                )
            )
        );
        d.prime = PrimeToken(
            address(new ERC1967Proxy(address(new PrimeToken()), abi.encodeCall(PrimeToken.initialize, (primeCap, deployer))))
        );
        d.reserve = Reserve(
            address(
                new ERC1967Proxy(
                    address(new Reserve()),
                    abi.encodeCall(
                        Reserve.initialize,
                        (IFlowToken(address(d.flow)), IPrimeToken(address(d.prime)), 9_000, 4_000, 250, 0, deployer)
                    )
                )
            )
        );
        d.market = PrimeMarket(
            address(
                new ERC1967Proxy(
                    address(new PrimeMarket()),
                    abi.encodeCall(
                        PrimeMarket.initialize,
                        (
                            IFlowToken(address(d.flow)),
                            IPrimeToken(address(d.prime)),
                            d.reserve,
                            50,
                            2_000,
                            1,
                            0,
                            deployer
                        )
                    )
                )
            )
        );

        d.reserve.setPrimeMarket(address(d.market));
        d.flow.configureProtocol(address(d.reserve), address(d.market));
        d.prime.setProtocolOperator(address(d.market), true);
        d.prime.setProtocolOperator(address(d.reserve), true);
        d.prime.setServiceWallet(address(d.reserve), true);

        d.prime.setProtocolOperator(deployer, true);
        d.prime.protocolMint(deployer, ownerPrimeAllocation);
        d.prime.setProtocolOperator(deployer, false);
        d.flow.seedReserve(flowSupply / 2);

        if (faucet != address(0)) {
            require(
                faucet != deployer && faucet != address(d.flow) && faucet != address(d.prime)
                    && faucet != address(d.reserve) && faucet != address(d.market),
                "invalid faucet address"
            );
            d.prime.setServiceWallet(faucet, true);
            if (faucetFlowAmount > 0) {
                d.flow.fundServiceWallet(faucet, faucetFlowAmount);
            } else {
                d.flow.setServiceWallet(faucet, true);
            }
        }

        require(d.flow.reserve() == address(d.reserve) && d.flow.primeMarket() == address(d.market), "FLOW wiring failed");
        require(d.reserve.primeMarket() == address(d.market), "Reserve wiring failed");
        require(d.prime.protocolOperators(address(d.market)), "PrimeMarket operator missing");
        require(d.prime.protocolOperators(address(d.reserve)), "Reserve operator missing");
        require(!d.prime.protocolOperators(deployer), "deployer PRIME operator remains");
        require(d.flow.balanceOf(address(d.reserve)) == flowSupply / 2, "reserve seed mismatch");
        require(d.prime.balanceOf(deployer) == ownerPrimeAllocation, "founder PRIME mismatch");
        if (faucet != address(0)) {
            require(d.flow.serviceWallets(faucet) && d.prime.serviceWallets(faucet), "faucet registration failed");
        }

        vm.stopBroadcast();
    }
}
