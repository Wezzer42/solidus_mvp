// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {SimpleERC20} from "./token/SimpleERC20.sol";
import {ProtocolUpgradeable} from "./upgrade/ProtocolUpgradeable.sol";

contract PrimeToken is SimpleERC20, ProtocolUpgradeable {
    uint256 public cap;
    mapping(address => bool) public protocolOperators;
    mapping(address => bool) public serviceWallets;

    event ProtocolOperatorSet(address indexed operator, bool allowed);
    event ServiceWalletSet(address indexed account);
    event PrimeMinted(address indexed to, uint256 amount);
    event PrimeBurned(address indexed from, uint256 amount);

    error NotProtocolOperator();
    error PrimeIsNonTransferable();
    error CapExceeded();
    error ServiceWalletForbidden();
    error ServiceWalletPermanent();
    error InvalidCap();

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(uint256 cap_, address owner_) external initializer {
        if (cap_ == 0) revert InvalidCap();
        __ProtocolUpgradeable_init(owner_);
        name = "Solidus PRIME";
        symbol = "PRIME";
        decimals = 18;
        cap = cap_;
    }

    modifier onlyProtocolOperator() {
        if (!protocolOperators[msg.sender]) revert NotProtocolOperator();
        _;
    }

    function setProtocolOperator(address operator, bool allowed) external onlyOwner whenMutable {
        protocolOperators[operator] = allowed;
        emit ProtocolOperatorSet(operator, allowed);
    }

    function setServiceWallet(address account, bool allowed) external onlyOwner whenMutable {
        if (!allowed) revert ServiceWalletPermanent();
        if (account == address(0) || serviceWallets[account] || balanceOf[account] != 0) {
            revert ServiceWalletForbidden();
        }
        serviceWallets[account] = true;
        emit ServiceWalletSet(account);
    }

    function protocolMint(address to, uint256 amount) external onlyProtocolOperator whenNotPaused {
        if (serviceWallets[to]) revert ServiceWalletForbidden();
        if (totalSupply + amount > cap) revert CapExceeded();
        _mint(to, amount);
        emit PrimeMinted(to, amount);
    }

    function protocolBurn(address from, uint256 amount) external onlyProtocolOperator whenNotPaused {
        if (serviceWallets[from]) revert ServiceWalletForbidden();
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
