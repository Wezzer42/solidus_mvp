// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import {UUPSUpgradeable} from "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";

/// @notice Shared UUPS + ownership + pre-audit mutability gate.
///         Call `freezeProtocol()` after audit to disable upgrades and parameter changes.
abstract contract ProtocolUpgradeable is Initializable, UUPSUpgradeable {
    address public owner;
    address public pendingOwner;
    bool public protocolFrozen;
    bool public protocolPaused;

    event ProtocolFrozen();
    event ProtocolPaused();
    event ProtocolUnpaused();
    event OwnershipTransferStarted(address indexed currentOwner, address indexed pendingOwner);
    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);

    error NotOwner();
    error NotPendingOwner();
    error ProtocolIsFrozen();
    error ProtocolIsPaused();
    error ZeroOwner();

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    modifier whenMutable() {
        if (protocolFrozen) revert ProtocolIsFrozen();
        _;
    }

    modifier whenNotPaused() {
        if (protocolPaused) revert ProtocolIsPaused();
        _;
    }

    function __ProtocolUpgradeable_init(address owner_) internal onlyInitializing {
        if (owner_ == address(0)) revert ZeroOwner();
        owner = owner_;
    }

    function transferOwnership(address newOwner) external onlyOwner {
        if (newOwner == address(0)) revert ZeroOwner();
        pendingOwner = newOwner;
        emit OwnershipTransferStarted(owner, newOwner);
    }

    function acceptOwnership() external {
        if (msg.sender != pendingOwner) revert NotPendingOwner();
        address previousOwner = owner;
        owner = msg.sender;
        pendingOwner = address(0);
        emit OwnershipTransferred(previousOwner, msg.sender);
    }

    /// @notice Emergency stop: blocks user-facing protocol operations until `unpauseProtocol()`.
    function pauseProtocol() external onlyOwner {
        protocolPaused = true;
        emit ProtocolPaused();
    }

    /// @notice Resumes protocol operations after an emergency pause.
    function unpauseProtocol() external onlyOwner {
        protocolPaused = false;
        emit ProtocolUnpaused();
    }

    /// @notice Post-audit transition: disables UUPS upgrades and `whenMutable` setters.
    function freezeProtocol() external onlyOwner {
        protocolFrozen = true;
        emit ProtocolFrozen();
    }

    function _authorizeUpgrade(address) internal view override onlyOwner {
        if (protocolFrozen) revert ProtocolIsFrozen();
    }
}
