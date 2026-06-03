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
    address public owner;
    address public pendingOwner;

    struct Asset {
        bool listed;
        uint256 flowToAssetRate;
        uint256 assetToFlowRate;
    }

    mapping(address => Asset) public assets;

    event AssetListed(address indexed token, uint256 flowToAssetRate, uint256 assetToFlowRate);
    event AssetRemoved(address indexed token);
    event FlowSold(
        address indexed user, address indexed tokenOut, uint256 flowIn, uint256 actualFlowIn, uint256 tokenOutAmount
    );
    event FlowBought(
        address indexed user, address indexed tokenIn, uint256 tokenInAmount, uint256 actualTokenIn, uint256 flowOut
    );
    event OwnershipTransferStarted(address indexed currentOwner, address indexed pendingOwner);
    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);

    error NotOwner();
    error NotPendingOwner();
    error InvalidToken();
    error AssetNotListed();
    error InvalidRate();
    error SlippageExceeded();
    error TransferFailed();

    constructor(IERC20Like flow_, address prime_) {
        flow = flow_;
        prime = prime_;
        owner = msg.sender;
    }

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    function listAsset(address token, uint256 flowToAssetRate, uint256 assetToFlowRate) external onlyOwner {
        if (token == address(0) || token == address(flow) || token == prime) revert InvalidToken();
        if (flowToAssetRate == 0 && assetToFlowRate == 0) revert InvalidRate();

        assets[token] = Asset({listed: true, flowToAssetRate: flowToAssetRate, assetToFlowRate: assetToFlowRate});
        emit AssetListed(token, flowToAssetRate, assetToFlowRate);
    }

    function removeAsset(address token) external onlyOwner {
        delete assets[token];
        emit AssetRemoved(token);
    }

    function sellFlow(address tokenOut, uint256 flowAmount, uint256 minTokenOut)
        external
        returns (uint256 tokenOutAmount)
    {
        Asset memory asset = assets[tokenOut];
        if (!asset.listed || asset.flowToAssetRate == 0) revert AssetNotListed();

        uint256 flowBefore = flow.balanceOf(address(this));
        if (!flow.transferFrom(msg.sender, address(this), flowAmount)) revert TransferFailed();
        uint256 actualFlowIn = flow.balanceOf(address(this)) - flowBefore;

        tokenOutAmount = (actualFlowIn * asset.flowToAssetRate) / 1e18;
        if (tokenOutAmount < minTokenOut) revert SlippageExceeded();
        if (!IERC20Like(tokenOut).transfer(msg.sender, tokenOutAmount)) revert TransferFailed();

        emit FlowSold(msg.sender, tokenOut, flowAmount, actualFlowIn, tokenOutAmount);
    }

    function buyFlow(address tokenIn, uint256 tokenAmount, uint256 minFlowOut) external returns (uint256 flowOut) {
        Asset memory asset = assets[tokenIn];
        if (!asset.listed || asset.assetToFlowRate == 0) revert AssetNotListed();

        IERC20Like token = IERC20Like(tokenIn);
        uint256 tokenBefore = token.balanceOf(address(this));
        if (!token.transferFrom(msg.sender, address(this), tokenAmount)) revert TransferFailed();
        uint256 actualTokenIn = token.balanceOf(address(this)) - tokenBefore;

        uint256 grossFlowOut = (actualTokenIn * asset.assetToFlowRate) / 1e18;
        uint256 userFlowBefore = flow.balanceOf(msg.sender);
        if (!flow.transfer(msg.sender, grossFlowOut)) revert TransferFailed();
        flowOut = flow.balanceOf(msg.sender) - userFlowBefore;

        if (flowOut < minFlowOut) revert SlippageExceeded();
        emit FlowBought(msg.sender, tokenIn, tokenAmount, actualTokenIn, flowOut);
    }

    function quoteSellFlow(address tokenOut, uint256 flowAmount) external view returns (uint256) {
        Asset memory asset = assets[tokenOut];
        if (!asset.listed || asset.flowToAssetRate == 0) return 0;
        return (flowAmount * asset.flowToAssetRate) / 1e18;
    }

    function quoteBuyFlow(address tokenIn, uint256 tokenAmount) external view returns (uint256) {
        Asset memory asset = assets[tokenIn];
        if (!asset.listed || asset.assetToFlowRate == 0) return 0;
        return (tokenAmount * asset.assetToFlowRate) / 1e18;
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
}
