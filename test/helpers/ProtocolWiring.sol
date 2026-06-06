// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ProtocolDeployer} from "./ProtocolDeployer.sol";

/// @notice Links the four proxies after deployment. Caller must be the protocol owner.
library ProtocolWiring {
    function wire(ProtocolDeployer.Deployment memory d) internal {
        d.reserve.setPrimeMarket(address(d.market));
        d.flow.configureProtocol(address(d.reserve), address(d.market));
        d.prime.setProtocolOperator(address(d.market), true);
        d.prime.setProtocolOperator(address(d.reserve), true);
        d.prime.setServiceWallet(address(d.reserve), true);
    }
}
