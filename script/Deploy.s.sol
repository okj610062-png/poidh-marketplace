// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {PoidhNFTMarketplace} from "../src/PoidhNFTMarketplace.sol";

/// @notice Deploys PoidhNFTMarketplace with the poidh collections of the
///         network this script runs on. Set NETWORK=base|arbitrum|mainnet.
contract Deploy is Script {
    // poidh NFT collections — checksummed (EIP-55)
    address constant POIDH_V1 = 0xdfFE8A4a4103f968Ffd61fd082D08c41dCf9b940;
    address constant POIDH_V2 = 0xDdfb1A53E7b73Dba09f79FCA24765C593D447a80;
    address constant POIDH_V3 = 0x27E117Cc9A8DA363442e7Bd0618939E3EEEACF6A;
    address constant POIDH_V3_MAINNET = 0x9c5F45D5e1382e4058D334d93C6c01442012a4D9;

    function _collections() internal view returns (address[] memory cols) {
        string memory net = vm.envString("NETWORK");
        bytes32 h = keccak256(bytes(net));

        if (h == keccak256("mainnet")) {
            cols = new address[](1);
            cols[0] = POIDH_V3_MAINNET;
        } else if (h == keccak256("arbitrum")) {
            cols = new address[](3);
            cols[0] = POIDH_V1;
            cols[1] = POIDH_V2;
            cols[2] = POIDH_V3;
        } else {
            // base
            cols = new address[](2);
            cols[0] = POIDH_V2;
            cols[1] = POIDH_V3;
        }
    }

    function run() external returns (PoidhNFTMarketplace market) {
        address[] memory cols = _collections();
        uint256 pk = vm.envUint("PRIVATE_KEY");

        vm.startBroadcast(pk);
        market = new PoidhNFTMarketplace(cols);
        vm.stopBroadcast();

        console.log("network:", vm.envString("NETWORK"));
        console.log("marketplace:", address(market));
        console.log("collections:", cols.length);
    }
}
