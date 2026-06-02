// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IPrimeToken {
    function totalSupply() external view returns (uint256);
    function cap() external view returns (uint256);
    function balanceOf(address account) external view returns (uint256);
    function protocolMint(address to, uint256 amount) external;
    function protocolBurn(address from, uint256 amount) external;
}

