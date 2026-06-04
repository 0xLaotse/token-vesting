// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {TokenVesting} from "../src/TokenVesting.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/// @notice Deploys a TokenVesting contract.
/// @dev Configure via environment variables:
///      TOKEN, BENEFICIARY, START, CLIFF_DURATION, DURATION, REVOCABLE, OWNER.
contract Deploy is Script {
    function run() external returns (TokenVesting vesting) {
        address token = vm.envAddress("TOKEN");
        address beneficiary = vm.envAddress("BENEFICIARY");
        uint64 start = uint64(vm.envUint("START"));
        uint64 cliffDuration = uint64(vm.envUint("CLIFF_DURATION"));
        uint64 duration = uint64(vm.envUint("DURATION"));
        bool revocable = vm.envBool("REVOCABLE");
        address owner = vm.envAddress("OWNER");

        vm.startBroadcast();
        vesting = new TokenVesting(IERC20(token), beneficiary, start, cliffDuration, duration, revocable, owner);
        vm.stopBroadcast();

        console.log("TokenVesting deployed at:", address(vesting));
    }
}
