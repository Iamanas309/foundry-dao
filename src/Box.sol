// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Ownable} from "lib/openzeppelin-contracts/contracts/access/Ownable.sol";

contract Box is Ownable {
    uint256 private s_number;

    event NumberChanged(uint256 number);
    constructor() Ownable(msg.sender) {}

    function storeOrChangeNumber(uint256 newNumber) external onlyOwner {
        s_number = newNumber;
        emit NumberChanged(s_number);
    }

    function getNumber() external view returns (uint256) {
        return s_number;
    }
}
