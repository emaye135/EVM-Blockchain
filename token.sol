// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;


contract myToken {
    string public name = "myToken";
    string public symbol = "EDM";
    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;


constructor( uint256 intialSupply) {
    totalSupply = intialSupply;
    balanceOf[msg.sender] = intialSupply;
}

function trasfer(address toWhom, uint256 value) public returns (bool success){
    require(balanceOf[msg.sender] >= value, "insufficient tokens, so2");
    balanceOf[msg.sender] -= value;
    balanceOf[toWhom] += value;
    return true;


}

}
