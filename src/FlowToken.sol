// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {SimpleERC20} from "./token/SimpleERC20.sol";
import {IPrimeMarket} from "./interfaces/IPrimeMarket.sol";

contract FlowToken is SimpleERC20 {
    uint256 public immutable maxSupply;
    uint256 public transferFeeBps;
    uint256 public inactivityPeriod;
    uint256 public inactivityFeeBps;

    address public owner;
    address public pendingOwner;
    address public reserve;
    address public primeMarket;
    bool public configured;

    mapping(address => uint256) public lastActivity;
    mapping(address => uint256) public lastPressureBlock;

    event ProtocolConfigured(address indexed reserve, address indexed primeMarket);
    event TransferFeePaid(address indexed from, uint256 fee);
    event ActivityRefreshed(address indexed account, uint256 timestamp);
    event InactivityPressureCollected(address indexed account, uint256 amount);
    event OwnershipTransferStarted(address indexed currentOwner, address indexed pendingOwner);
    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);

    error NotOwner();
    error NotPendingOwner();
    error NotReserve();
    error AlreadyConfigured();
    error NotConfigured();
    error FeeTooHigh();
    error AccountActive();
    error DirectReserveTransferForbidden();
    error SelfTransferForbidden();

    constructor(uint256 maxSupply_, uint256 transferFeeBps_, uint256 inactivityPeriod_, uint256 inactivityFeeBps_)
        SimpleERC20("Solidus FLOW", "FLOW", 18)
    {
        if (transferFeeBps_ > 200 || inactivityFeeBps_ > 1_000) revert FeeTooHigh();
        owner = msg.sender;
        maxSupply = maxSupply_;
        transferFeeBps = transferFeeBps_;
        inactivityPeriod = inactivityPeriod_;
        inactivityFeeBps = inactivityFeeBps_;
        _mint(msg.sender, maxSupply_);
        lastActivity[msg.sender] = block.timestamp;
    }

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    modifier onlyConfigured() {
        if (!configured) revert NotConfigured();
        _;
    }

    function configureProtocol(address reserve_, address primeMarket_) external onlyOwner {
        if (configured) revert AlreadyConfigured();
        reserve = reserve_;
        primeMarket = primeMarket_;
        configured = true;
        emit ProtocolConfigured(reserve_, primeMarket_);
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

    function transfer(address to, uint256 amount) public override onlyConfigured returns (bool) {
        _transferWithProtocolFee(msg.sender, to, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) public override onlyConfigured returns (bool) {
        uint256 currentAllowance = allowance[from][msg.sender];
        if (currentAllowance < amount) revert InsufficientAllowance();
        if (currentAllowance != type(uint256).max) {
            allowance[from][msg.sender] = currentAllowance - amount;
            emit Approval(from, msg.sender, allowance[from][msg.sender]);
        }
        _transferWithProtocolFee(from, to, amount);
        return true;
    }

    function collectInactivityPressure(address account) external onlyConfigured returns (uint256 amount) {
        if (block.timestamp < lastActivity[account] + inactivityPeriod) revert AccountActive();
        if (lastPressureBlock[account] == block.number) revert AccountActive();
        amount = (balanceOf[account] * inactivityFeeBps) / 10_000;
        if (amount == 0) return 0;

        _transfer(account, reserve, amount);
        lastActivity[account] = block.timestamp;
        lastPressureBlock[account] = block.number;
        emit InactivityPressureCollected(account, amount);
        emit ActivityRefreshed(account, block.timestamp);
    }

    function seedReserve(uint256 amount) external onlyOwner onlyConfigured {
        _transfer(msg.sender, reserve, amount);
        lastActivity[msg.sender] = block.timestamp;
        emit ActivityRefreshed(msg.sender, block.timestamp);
    }

    function reserveTransfer(address to, uint256 amount) external {
        if (msg.sender != reserve) revert NotReserve();
        _transfer(reserve, to, amount);
        lastActivity[to] = block.timestamp;
        emit ActivityRefreshed(to, block.timestamp);
    }

    function activeSupply() external view returns (uint256) {
        return totalSupply - balanceOf[reserve];
    }

    function _transferWithProtocolFee(address from, address to, uint256 amount) internal {
        if (from == to) revert SelfTransferForbidden();
        if (to == reserve) revert DirectReserveTransferForbidden();

        uint256 fee = (amount * transferFeeBps) / 10_000;
        uint256 net = amount - fee;

        if (fee > 0) {
            _transfer(from, reserve, fee);
            emit TransferFeePaid(from, fee);
        }
        _transfer(from, to, net);

        lastActivity[from] = block.timestamp;
        lastActivity[to] = block.timestamp;
        emit ActivityRefreshed(from, block.timestamp);
        emit ActivityRefreshed(to, block.timestamp);

        if (primeMarket != address(0)) {
            IPrimeMarket(primeMarket).onFlowTransfer(from, to, amount, net);
        }
    }
}
