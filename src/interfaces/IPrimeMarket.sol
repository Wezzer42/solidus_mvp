// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IPrimeMarket {
    function onFlowTransfer(address from, address to, uint256 grossAmount, uint256 netAmount) external;
}

