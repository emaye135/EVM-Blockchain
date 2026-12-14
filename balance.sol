// SPDX-License-Identifier: MIT
pragma solidity >=0.6.12 <0.9.0;


contract MyContract {
    address public lastSender;

    function recieve() external payable {
        lastSender = msg.sender;
    } 

    function getBalance() public view returns (uint) {
        return address(this).balance;

    }
    function pay(address payable addr) public payable {
        (bool sent, ) = addr.call{value: 1 ether}("");
        require(sent, "Error sending eth.");
    }

}
