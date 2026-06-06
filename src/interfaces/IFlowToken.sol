// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IFlowToken {
    function totalSupply() external view returns (uint256);
    function balanceOf(address account) external view returns (uint256);
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function reserveTransfer(address to, uint256 amount) external;
    function activeSupply() external view returns (uint256);
    function serviceWallets(address account) external view returns (bool);
}
