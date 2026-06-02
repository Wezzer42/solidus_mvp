// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {SimpleERC20} from "./token/SimpleERC20.sol";

contract PrimeToken is SimpleERC20 {
    uint256 public immutable cap;
    address public owner;
    address public pendingOwner;
    mapping(address => bool) public protocolOperators;

    event ProtocolOperatorSet(address indexed operator, bool allowed);
    event PrimeMinted(address indexed to, uint256 amount);
    event PrimeBurned(address indexed from, uint256 amount);
    event OwnershipTransferStarted(address indexed currentOwner, address indexed pendingOwner);
    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);

    error NotOwner();
    error NotPendingOwner();
    error NotProtocolOperator();
    error PrimeIsNonTransferable();
    error CapExceeded();

    constructor(uint256 cap_) SimpleERC20("Solidus PRIME", "PRIME", 18) {
        owner = msg.sender;
        cap = cap_;
    }

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    modifier onlyProtocolOperator() {
        if (!protocolOperators[msg.sender]) revert NotProtocolOperator();
        _;
    }

    function setProtocolOperator(address operator, bool allowed) external onlyOwner {
        protocolOperators[operator] = allowed;
        emit ProtocolOperatorSet(operator, allowed);
    }

    function transferOwnership(address newOwner) external onlyOwner {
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

    function protocolMint(address to, uint256 amount) external onlyProtocolOperator {
        if (totalSupply + amount > cap) revert CapExceeded();
        _mint(to, amount);
        emit PrimeMinted(to, amount);
    }

    function protocolBurn(address from, uint256 amount) external onlyProtocolOperator {
        _burn(from, amount);
        emit PrimeBurned(from, amount);
    }

    function transfer(address, uint256) public pure override returns (bool) {
        revert PrimeIsNonTransferable();
    }

    function transferFrom(address, address, uint256) public pure override returns (bool) {
        revert PrimeIsNonTransferable();
    }

    function approve(address, uint256) public pure override returns (bool) {
        revert PrimeIsNonTransferable();
    }
}
