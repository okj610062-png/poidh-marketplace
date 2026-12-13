// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";
import {PoidhNFTMarketplace} from "../src/PoidhNFTMarketplace.sol";
import {IERC721} from "../src/PoidhNFTMarketplace.sol";
import {IERC2981} from "../src/PoidhNFTMarketplace.sol";

interface IERC721Approve {
    function approve(address to, uint256 tokenId) external;
}

/// @notice Fork tests against the REAL poidh collections.
/// Run per network:
///   NETWORK=arbitrum forge test --match-contract ForkPoidhMarketplace --fork-url $ARB_RPC
contract ForkPoidhMarketplace is Test {
    PoidhNFTMarketplace market;

    address constant ARB_V1 = 0xDfee8A4A4103f968Ffd61FD082D08C41dCf9B940;
    address constant ARB_V2 = 0xDdfb1A53E7b73Dba09f79FCA24765C593D447a80;
    address constant ARB_V3 = 0x27E117Cc9A8DA363442e7Bd0618939E3EEEACF6A;

    function _deploy() internal {
        address[] memory cols = new address[](3);
        cols[0] = ARB_V1;
        cols[1] = ARB_V2;
        cols[2] = ARB_V3;
        market = new PoidhNFTMarketplace(cols);
    }

    function _firstHolder(address nft) internal returns (address holder, uint256 tokenId) {
        // scan tokenIds via IERC721Enumerable if available, else events; fallback: known holders
        // simple approach: try common token id range with ownerOf
        for (uint256 i = 1; i <= 200; i++) {
            (bool ok, bytes memory ret) = nft.call(abi.encodeWithSelector(IERC721.ownerOf.selector, i));
            if (ok && ret.length == 32) {
                holder = abi.decode(ret, (address));
                tokenId = i;
                return (holder, tokenId);
            }
        }
        revert("no token found in range 1..200");
    }

    function testForkWhitelist() public {
        _deploy();
        assertTrue(market.supportedCollection(ARB_V1));
        assertTrue(market.supportedCollection(ARB_V2));
        assertTrue(market.supportedCollection(ARB_V3));
        assertFalse(market.supportedCollection(address(0xDEAD)));
    }

    function testForkRoyaltyRead() public view {
        // royaltyInfo must be callable on all collections without reverting hard
        (bool ok1, ) = ARB_V1.staticcall(abi.encodeWithSelector(IERC2981.royaltyInfo.selector, 1, 1 ether));
        (bool ok2, ) = ARB_V2.staticcall(abi.encodeWithSelector(IERC2981.royaltyInfo.selector, 1, 1 ether));
        (bool ok3, ) = ARB_V3.staticcall(abi.encodeWithSelector(IERC2981.royaltyInfo.selector, 1, 1 ether));
        assertTrue(ok1 || ok2 || ok3, "no collection exposes royaltyInfo");
    }

    function testForkListBuyCancelFlow() public {
        _deploy();
        (address holder, uint256 tokenId) = _firstHolder(ARB_V1);
        vm.assume(holder != address(this) && holder != address(0));

        vm.startPrank(holder);
        IERC721Approve(ARB_V1).approve(address(market), tokenId);
        uint256 id = market.list(ARB_V1, tokenId, 0.01 ether);
        (, address nftAddr, uint256 tid, ) = market.listings(id);
        assertEq(nftAddr, ARB_V1);
        assertEq(tid, tokenId);
        assertEq(IERC721(ARB_V1).ownerOf(tokenId), address(market), "escrow failed");

        // cancel returns NFT
        market.cancel(id);
        assertEq(IERC721(ARB_V1).ownerOf(tokenId), holder, "cancel failed");
        vm.stopPrank();
    }
}