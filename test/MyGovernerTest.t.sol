// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test, console} from "forge-std/Test.sol";
import {Box} from "src/Box.sol";
import {GovToken} from "src/GovToken.sol";
import {MyGovernor} from "src/MyGovernor.sol";
import {TimeLock} from "src/TimeLock.sol";
import {
    TimelockController
} from "@openzeppelin/contracts/governance/TimelockController.sol";

contract MyGovernorTest is Test {
    Box box;
    GovToken govTok;
    MyGovernor myGov;
    TimeLock timeLock;

    address[] targets;
    uint256[] values;
    bytes[] calldatas;
    bytes32 descriptionHash;

    address public user = makeAddr("user");
    uint256 public constant INITIAL_SUPPLY = 100 ether;

    uint256 public constant MIN_DELAY = 3600; // 1 hour
    uint256 public constant VOTING_DELAY = 1; // 1 block
    uint256 public constant VOTING_PERIOD = 50400; // ~1 week

    address[] proposers; // empty = anyone can propose
    address[] executors; // empty = anyone can execute

    function setUp() public {
        // 1. Deploy the governance token
        govTok = new GovToken();

        // 2. Mint tokens to user and activate voting power
        govTok.mint(user, INITIAL_SUPPLY);
        vm.startPrank(user);
        govTok.delegate(user); // activate voting power
        vm.stopPrank();

        // 3. Deploy TimeLock
        timeLock = new TimeLock(MIN_DELAY, proposers, executors);

        // 4. Deploy Governor (needs token + timelock)
        myGov = new MyGovernor(govTok, timeLock);

        // 5. Deploy Box
        box = new Box();

        // 6. Set up roles
        bytes32 proposerRole = timeLock.PROPOSER_ROLE();
        bytes32 executorRole = timeLock.EXECUTOR_ROLE();
        bytes32 adminRole = timeLock.DEFAULT_ADMIN_ROLE();

        // Only the Governor can propose to the timelock
        timeLock.grantRole(proposerRole, address(myGov));
        // Anyone can execute
        timeLock.grantRole(executorRole, address(0));
        // Revoke admin from deployer — no single person is in charge now
        timeLock.revokeRole(adminRole, msg.sender);

        // 7. Transfer Box ownership to TimeLock
        // Now only a successful DAO vote can call storeOrChangeNumber()
        box.transferOwnership(address(timeLock));
    }

    function testCantUpdateBoxWithoutGovernance() public {
        vm.expectRevert();
        box.storeOrChangeNumber(2);
    }

    function testGovernanceUpdatesBox() public {
        uint256 valueToStore = 888;
        string memory description = "store 888 in box";

        targets.push(address(box));
        values.push(0);
        calldatas.push(
            abi.encodeWithSignature(
                "storeOrChangeNumber(uint256)",
                valueToStore
            )
        );

        // 1. PROPOSE FIRST
        vm.prank(user);
        uint256 proposalId = myGov.propose(
            targets,
            values,
            calldatas,
            description
        );

        // Now you can check state — it will be Pending
        console.log(
            "State after propose (expect 0=Pending):",
            uint256(myGov.state(proposalId))
        );

        // 2. Wait for voting delay to pass
        vm.warp(block.timestamp + VOTING_DELAY + 1);
        vm.roll(block.number + VOTING_DELAY + 1);

        // Now state should be Active
        console.log(
            "State after delay (expect 1=Active):",
            uint256(myGov.state(proposalId))
        );

        // 3. VOTE
        string memory reason = "My choice";
        uint8 support = 1; // 1 = YES

        vm.prank(user);
        myGov.castVoteWithReason(proposalId, support, reason);

        // 4. Wait for voting period to end
        vm.warp(block.timestamp + VOTING_PERIOD + 1);
        vm.roll(block.number + VOTING_PERIOD + 1);

        // State should be Succeeded
        console.log(
            "State after voting (expect 4=Succeeded):",
            uint256(myGov.state(proposalId))
        );

        // 5. QUEUE into timelock
        bytes32 descHash = keccak256(bytes(description));
        myGov.queue(targets, values, calldatas, descHash);

        // 6. Wait for timelock delay
        vm.warp(block.timestamp + MIN_DELAY + 1);
        vm.roll(block.number + MIN_DELAY + 1);

        // 7. EXECUTE
        myGov.execute(targets, values, calldatas, descHash);

        assertEq(box.getNumber(), 888);
        console.log("Box number:", box.getNumber());
    }
}
