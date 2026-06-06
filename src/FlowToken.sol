// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {SimpleERC20} from "./token/SimpleERC20.sol";
import {IPrimeMarket} from "./interfaces/IPrimeMarket.sol";
import {ProtocolUpgradeable} from "./upgrade/ProtocolUpgradeable.sol";

contract FlowToken is SimpleERC20, ProtocolUpgradeable {
    uint256 public maxSupply;
    uint256 public transferFeeBps;
    uint256 public inactivityPeriod;
    uint256 public inactivityFeeBps;

    address public reserve;
    address public primeMarket;
    bool public configured;

    mapping(address => uint256) public lastActivity;
    mapping(address => uint256) public lastPressureBlock;
    mapping(address => bool) public serviceWallets;
    mapping(address => uint256) public inactivityCheckpoint;

    event ProtocolConfigured(address indexed reserve, address indexed primeMarket);
    event TransferFeePaid(address indexed from, uint256 fee);
    event ActivityRefreshed(address indexed account, uint256 timestamp);
    event InactivityPressureCollected(address indexed account, uint256 amount);
    event ServiceWalletSet(address indexed account, bool allowed);
    event FlowParametersUpdated(uint256 transferFeeBps, uint256 inactivityPeriod, uint256 inactivityFeeBps);

    error NotReserve();
    error AlreadyConfigured();
    error NotConfigured();
    error FeeTooHigh();
    error AccountActive();
    error DirectReserveTransferForbidden();
    error SelfTransferForbidden();
    error ServiceWalletProtected();
    error InvalidServiceWallet();
    error ServiceWalletInboundForbidden();
    error ServiceWalletPermanent();
    error ReserveProtected();
    error ZeroTransferAmount();
    error TransferFeeRequired();
    error InvalidProtocolAddress();
    error InvalidSupply();
    error InvalidInactivityPeriod();

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(
        uint256 maxSupply_,
        uint256 transferFeeBps_,
        uint256 inactivityPeriod_,
        uint256 inactivityFeeBps_,
        address owner_
    ) external initializer {
        if (maxSupply_ == 0) revert InvalidSupply();
        if (transferFeeBps_ == 0) revert TransferFeeRequired();
        if (inactivityPeriod_ == 0) revert InvalidInactivityPeriod();
        if (transferFeeBps_ > 200 || inactivityFeeBps_ > 1_000) revert FeeTooHigh();
        __ProtocolUpgradeable_init(owner_);
        name = "Solidus FLOW";
        symbol = "FLOW";
        decimals = 18;
        maxSupply = maxSupply_;
        transferFeeBps = transferFeeBps_;
        inactivityPeriod = inactivityPeriod_;
        inactivityFeeBps = inactivityFeeBps_;
        _mint(owner_, maxSupply_);
        lastActivity[owner_] = block.timestamp;
        inactivityCheckpoint[owner_] = block.timestamp;
    }

    modifier onlyConfigured() {
        if (!configured) revert NotConfigured();
        _;
    }

    function setFlowParameters(uint256 transferFeeBps_, uint256 inactivityPeriod_, uint256 inactivityFeeBps_)
        external
        onlyOwner
        whenMutable
    {
        if (transferFeeBps_ == 0) revert TransferFeeRequired();
        if (inactivityPeriod_ == 0) revert InvalidInactivityPeriod();
        if (transferFeeBps_ > 200 || inactivityFeeBps_ > 1_000) revert FeeTooHigh();
        transferFeeBps = transferFeeBps_;
        inactivityPeriod = inactivityPeriod_;
        inactivityFeeBps = inactivityFeeBps_;
        emit FlowParametersUpdated(transferFeeBps_, inactivityPeriod_, inactivityFeeBps_);
    }

    function configureProtocol(address reserve_, address primeMarket_) external onlyOwner whenMutable {
        if (configured) revert AlreadyConfigured();
        if (
            reserve_ == address(0) || primeMarket_ == address(0) || reserve_ == primeMarket_ || reserve_.code.length == 0
                || primeMarket_.code.length == 0
        ) {
            revert InvalidProtocolAddress();
        }
        reserve = reserve_;
        primeMarket = primeMarket_;
        configured = true;
        emit ProtocolConfigured(reserve_, primeMarket_);
    }

    function setServiceWallet(address account, bool allowed) external onlyOwner whenMutable {
        if (!allowed) revert ServiceWalletPermanent();
        _setServiceWallet(account, allowed);
    }

    function fundServiceWallet(address account, uint256 amount)
        external
        onlyOwner
        onlyConfigured
        whenMutable
        whenNotPaused
    {
        if (serviceWallets[account]) revert InvalidServiceWallet();
        _validateServiceWallet(account);
        _transfer(msg.sender, account, amount);
        _setServiceWallet(account, true);
    }

    function transfer(address to, uint256 amount) public override onlyConfigured whenNotPaused returns (bool) {
        _transferWithProtocolFee(msg.sender, to, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount)
        public
        override
        onlyConfigured
        whenNotPaused
        returns (bool)
    {
        uint256 currentAllowance = allowance[from][msg.sender];
        if (currentAllowance < amount) revert InsufficientAllowance();
        if (currentAllowance != type(uint256).max) {
            allowance[from][msg.sender] = currentAllowance - amount;
            emit Approval(from, msg.sender, allowance[from][msg.sender]);
        }
        _transferWithProtocolFee(from, to, amount);
        return true;
    }

    function collectInactivityPressure(address account) external onlyConfigured whenNotPaused returns (uint256 amount) {
        if (account == reserve) revert ReserveProtected();
        if (serviceWallets[account]) revert ServiceWalletProtected();
        uint256 checkpoint = inactivityCheckpoint[account];
        if (checkpoint == 0 || block.timestamp < checkpoint + inactivityPeriod) revert AccountActive();
        if (lastPressureBlock[account] == block.number) revert AccountActive();
        amount = (balanceOf[account] * inactivityFeeBps) / 10_000;
        if (amount == 0) return 0;

        _transfer(account, reserve, amount);
        inactivityCheckpoint[account] = block.timestamp;
        lastPressureBlock[account] = block.number;
        emit InactivityPressureCollected(account, amount);
    }

    function seedReserve(uint256 amount) external onlyOwner onlyConfigured whenMutable whenNotPaused {
        _transfer(msg.sender, reserve, amount);
    }

    function reserveTransfer(address to, uint256 amount) external whenNotPaused {
        if (msg.sender != reserve) revert NotReserve();
        if (serviceWallets[to]) revert ServiceWalletInboundForbidden();
        _transfer(reserve, to, amount);
        _startInactivityPeriod(to);
    }

    function activeSupply() external view returns (uint256) {
        return totalSupply - balanceOf[reserve];
    }

    function _transferWithProtocolFee(address from, address to, uint256 amount) internal {
        if (amount == 0) revert ZeroTransferAmount();
        if (from == to) revert SelfTransferForbidden();
        if (to == reserve) revert DirectReserveTransferForbidden();
        if (serviceWallets[to]) revert ServiceWalletInboundForbidden();

        bool serviceTransfer = serviceWallets[from];
        uint256 fee = serviceTransfer ? 0 : (amount * transferFeeBps) / 10_000;
        uint256 net = amount - fee;

        if (fee > 0) {
            _transfer(from, reserve, fee);
            emit TransferFeePaid(from, fee);
        }
        _transfer(from, to, net);
        _startInactivityPeriod(to);

        if (!serviceTransfer) {
            lastActivity[from] = block.timestamp;
            inactivityCheckpoint[from] = block.timestamp;
            emit ActivityRefreshed(from, block.timestamp);
        }

        if (primeMarket != address(0) && !serviceTransfer) {
            IPrimeMarket(primeMarket).onFlowTransfer(from, to, amount, net);
        }
    }

    function _setServiceWallet(address account, bool allowed) internal {
        _validateServiceWallet(account);
        if (serviceWallets[account]) revert InvalidServiceWallet();
        serviceWallets[account] = allowed;
        emit ServiceWalletSet(account, allowed);
    }

    function _validateServiceWallet(address account) internal view {
        if (account == address(0) || account == reserve || account == primeMarket) revert InvalidServiceWallet();
    }

    function _startInactivityPeriod(address account) internal {
        if (inactivityCheckpoint[account] == 0 && balanceOf[account] > 0) {
            inactivityCheckpoint[account] = block.timestamp;
        }
    }
}
