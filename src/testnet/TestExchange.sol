// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IERC20Like {
    function balanceOf(address account) external view returns (uint256);
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
}

contract TestExchange {
    IERC20Like public immutable flow;
    address public immutable prime;

    struct FlowOrder {
        address seller;
        address paymentToken; // address(0) means native testnet ETH.
        uint256 flowAmount;
        uint256 paymentAmount;
        bool active;
    }

    uint256 public nextOrderId = 1;
    mapping(uint256 => FlowOrder) public orders;
    bool private locked;

    event FlowOrderPlaced(
        uint256 indexed orderId,
        address indexed seller,
        address indexed paymentToken,
        uint256 flowAmount,
        uint256 paymentAmount
    );
    event FlowOrderCancelled(uint256 indexed orderId, address indexed seller);
    event FlowOrderFilled(
        uint256 indexed orderId,
        address indexed buyer,
        address indexed seller,
        address paymentToken,
        uint256 flowAmount,
        uint256 paymentAmount
    );

    error InvalidToken();
    error InvalidOrder();
    error NotSeller();
    error OrderInactive();
    error IncorrectNativePayment();
    error TransferFailed();
    error ReentrantCall();

    constructor(IERC20Like flow_, address prime_) {
        flow = flow_;
        prime = prime_;
    }

    receive() external payable {}

    modifier nonReentrant() {
        if (locked) revert ReentrantCall();
        locked = true;
        _;
        locked = false;
    }

    function placeFlowSellOrder(address paymentToken, uint256 flowAmount, uint256 paymentAmount)
        external
        returns (uint256 orderId)
    {
        if (paymentToken == address(flow) || paymentToken == prime) revert InvalidToken();
        if (flowAmount == 0 || paymentAmount == 0) revert InvalidOrder();

        orderId = nextOrderId++;
        orders[orderId] = FlowOrder({
            seller: msg.sender,
            paymentToken: paymentToken,
            flowAmount: flowAmount,
            paymentAmount: paymentAmount,
            active: true
        });

        emit FlowOrderPlaced(orderId, msg.sender, paymentToken, flowAmount, paymentAmount);
    }

    function cancelFlowSellOrder(uint256 orderId) external {
        FlowOrder storage order = orders[orderId];
        if (!order.active) revert OrderInactive();
        if (order.seller != msg.sender) revert NotSeller();

        order.active = false;

        emit FlowOrderCancelled(orderId, msg.sender);
    }

    function fillFlowSellOrder(uint256 orderId) external payable nonReentrant {
        FlowOrder storage order = orders[orderId];
        if (!order.active) revert OrderInactive();

        address seller = order.seller;
        address paymentToken = order.paymentToken;
        uint256 flowAmount = order.flowAmount;
        uint256 paymentAmount = order.paymentAmount;

        order.active = false;

        if (!flow.transferFrom(seller, msg.sender, flowAmount)) revert TransferFailed();
        if (paymentToken == address(0)) {
            if (msg.value != paymentAmount) revert IncorrectNativePayment();
            (bool paid,) = seller.call{value: paymentAmount}("");
            if (!paid) revert TransferFailed();
        } else {
            if (msg.value != 0) revert IncorrectNativePayment();
            if (!IERC20Like(paymentToken).transferFrom(msg.sender, seller, paymentAmount)) revert TransferFailed();
        }

        emit FlowOrderFilled(orderId, msg.sender, seller, paymentToken, flowAmount, paymentAmount);
    }
}
