// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {FlowToken} from "../src/FlowToken.sol";
import {ProtocolUpgradeable} from "../src/upgrade/ProtocolUpgradeable.sol";
import {ProtocolDeployHelper} from "./helpers/ProtocolDeployHelper.sol";

contract FlowTokenV2 is FlowToken {
    function version() external pure returns (string memory) {
        return "v2";
    }
}

contract UpgradeTest is Test, ProtocolDeployHelper {
    FlowToken internal flow;

    function setUp() public {
        (flow,,,) = _deployProtocol(30 days, 0, 1, 0);
    }

    function testOwnerCanUpgradeImplementation() public {
        FlowTokenV2 nextImpl = new FlowTokenV2();
        flow.upgradeToAndCall(address(nextImpl), "");

        assertEq(FlowTokenV2(address(flow)).version(), "v2");
        assertEq(flow.maxSupply(), 1_000_000 ether);
    }

    function testFreezeBlocksUpgradeAndParameterChanges() public {
        flow.freezeProtocol();

        FlowTokenV2 nextImpl = new FlowTokenV2();
        vm.expectRevert(ProtocolUpgradeable.ProtocolIsFrozen.selector);
        flow.upgradeToAndCall(address(nextImpl), "");

        vm.expectRevert(ProtocolUpgradeable.ProtocolIsFrozen.selector);
        flow.setFlowParameters(20, 1 days, 100);
    }

    function testNonOwnerCannotUpgrade() public {
        FlowTokenV2 nextImpl = new FlowTokenV2();
        vm.prank(address(0xBEEF));
        vm.expectRevert(ProtocolUpgradeable.NotOwner.selector);
        flow.upgradeToAndCall(address(nextImpl), "");
    }
}
