// SPDX-License-Identifier: MIT
// Copyright 2025, NoFeeSwap LLC - All rights reserved.
pragma solidity ^0.8.28;

import "../contracts/utilities/Price.sol";
import "../contracts/helpers/PriceWrapper.sol";
import "../contracts/utilities/X15.sol";
import "../contracts/utilities/X59.sol";
import "../contracts/utilities/X216.sol";

/// @title Echidna Property Tests for Price.sol
/// @notice This contract tests the PriceLibrary functions using property-based fuzzing
/// @dev Echidna will call these functions with random inputs trying to break the assertions
///
/// WHAT THIS CONTRACT DOES:
/// - Replicates Python tests but with RANDOM inputs (not just 3 test cases)
/// - Tests memory safety (no corruption)
/// - Tests mathematical correctness
/// - Runs 50,000+ test cases automatically
contract EchidnaPrice {
    using PriceLibrary for uint256;
    
    PriceWrapper public wrapper;
    
    // Test value ranges (from the Python test file)
    // X59: valid range is 1 to 2^64 - 1 (thirtyTwoX59 = 32 << 59)
    uint256 constant MIN_LOG_PRICE = 1;
    uint256 constant MAX_LOG_PRICE = uint256(int256(X59.unwrap(thirtyTwoX59))) - 1;
    
    // X216: valid range is 1 to oneX216 - 1
    uint256 constant MIN_SQRT = 1;
    uint256 constant MAX_SQRT = uint256(int256(X216.unwrap(oneX216))) - 1;
    
    // X15: valid range is 0 to oneX15
    uint256 constant MIN_HEIGHT = 0;
    uint256 constant MAX_HEIGHT = uint256(X15.unwrap(oneX15));
    
    constructor() {
        wrapper = new PriceWrapper();
    }
    
    /**************************************************************************
     * PROPERTY 1: storePrice with 3 parameters - Data Round-trip
     * 
     * EXPLANATION: This replicates test_storePrice1 from the Python tests.
     * When we store (logPrice, sqrtPrice, sqrtInversePrice) and read them back,
     * all values should be IDENTICAL.
     * 
     * WHY THIS MATTERS:
     * - Tests that memory layout is correct
     * - Tests that pointer arithmetic is correct
     * - Tests that no data is lost or corrupted during storage
     * 
     * ECHIDNA WILL:
     * - Call this thousands of times with random valid inputs
     * - Try to find ANY input combination where values don't match
     **************************************************************************/
    
    function echidna_storePrice_3param_roundtrip(
        uint256 _logPrice,
        uint256 _sqrtPrice,
        uint256 _sqrtInversePrice
    ) public returns (bool) {
        // Constrain inputs to valid ranges
        // Echidna provides random uint256, we map them to valid ranges
        X59 logPrice = X59.wrap(int256(MIN_LOG_PRICE + (_logPrice % (MAX_LOG_PRICE - MIN_LOG_PRICE + 1))));
        X216 sqrtPrice = X216.wrap(int256(MIN_SQRT + (_sqrtPrice % (MAX_SQRT - MIN_SQRT + 1))));
        X216 sqrtInversePrice = X216.wrap(int256(MIN_SQRT + (_sqrtInversePrice % (MAX_SQRT - MIN_SQRT + 1))));
        
        // Store and retrieve
        (X59 logResult, X216 sqrtResult, X216 sqrtInverseResult) = 
            wrapper.storePrice(logPrice, sqrtPrice, sqrtInversePrice);
        
        // ASSERTION: All values must match exactly
        return (logResult == logPrice && 
                sqrtResult == sqrtPrice && 
                sqrtInverseResult == sqrtInversePrice);
    }
    
    /**************************************************************************
     * PROPERTY 2: storePrice with height - Data Round-trip
     * 
     * EXPLANATION: This replicates test_storePrice2 from Python tests.
     * Tests the 4-parameter version with height included.
     **************************************************************************/
    
    function echidna_storePrice_with_height_roundtrip(
        uint256 _height,
        uint256 _logPrice,
        uint256 _sqrtPrice,
        uint256 _sqrtInversePrice
    ) public returns (bool) {
        // Constrain to valid ranges
        X15 height = X15.wrap(MIN_HEIGHT + (_height % (MAX_HEIGHT - MIN_HEIGHT + 1)));
        X59 logPrice = X59.wrap(int256(MIN_LOG_PRICE + (_logPrice % (MAX_LOG_PRICE - MIN_LOG_PRICE + 1))));
        X216 sqrtPrice = X216.wrap(int256(MIN_SQRT + (_sqrtPrice % (MAX_SQRT - MIN_SQRT + 1))));
        X216 sqrtInversePrice = X216.wrap(int256(MIN_SQRT + (_sqrtInversePrice % (MAX_SQRT - MIN_SQRT + 1))));
        
        // Store and retrieve
        (X15 heightResult, X59 logResult, X216 sqrtResult, X216 sqrtInverseResult) = 
            wrapper.storePrice(height, logPrice, sqrtPrice, sqrtInversePrice);
        
        // ASSERTION: All values must match exactly
        return (heightResult == height &&
                logResult == logPrice && 
                sqrtResult == sqrtPrice && 
                sqrtInverseResult == sqrtInversePrice);
    }
    
    /**************************************************************************
     * PROPERTY 3: storePrice with calculation - Mathematical Correctness
     * 
     * EXPLANATION: This replicates test_storePrice0 from Python.
     * When we give only logPrice, the wrapper should:
     * 1. Calculate sqrtPrice = (2^216) * exp(-logPrice / 2^60)
     * 2. Calculate sqrtInversePrice = (2^216) * exp(-16 + logPrice / 2^60)
     * 
     * We can't check exact exponential values in Solidity (no floating point),
     * but we can check that:
     * - logPrice is stored correctly
     * - sqrtPrice and sqrtInversePrice are calculated (non-zero)
     * - Results are within valid range (< oneX216)
     * 
     * NOTE: The Python test checks ±1 tolerance on the exponential calculations.
     * In Echidna, we verify that the exp() function was called and produced
     * valid outputs.
     **************************************************************************/
    
    function echidna_storePrice_with_exp_calculation(
        uint256 _logPrice
    ) public returns (bool) {
        // Constrain to valid range for exp calculation
        X59 logPrice = X59.wrap(int256(MIN_LOG_PRICE + (_logPrice % (MAX_LOG_PRICE - MIN_LOG_PRICE + 1))));
        
        // Store with automatic sqrt calculation
        (X59 logResult, X216 sqrtResult, X216 sqrtInverseResult) = 
            wrapper.storePrice(logPrice);
        
        // ASSERTIONS:
        // 1. logPrice stored correctly
        bool logMatches = (logResult == logPrice);
        
        // 2. sqrtPrice is valid (positive and less than oneX216)
        bool sqrtValid = (sqrtResult > zeroX216 && sqrtResult < oneX216);
        
        // 3. sqrtInversePrice is valid (positive and less than oneX216)
        bool sqrtInverseValid = (sqrtInverseResult > zeroX216 && sqrtInverseResult < oneX216);
        
        return logMatches && sqrtValid && sqrtInverseValid;
    }
    
    /**************************************************************************
     * PROPERTY 4: Memory Corruption Test (Step 7 Requirement)
     * 
     * EXPLANATION: This is the "extended test" from the assignment.
     * We need to verify that storePrice doesn't corrupt memory outside its
     * designated area.
     * 
     * HOW IT WORKS:
     * 1. Choose a random memory location (provided by Echidna)
     * 2. Write sentinel values BEFORE and AFTER the price storage area
     * 3. Call storePrice (which writes 62 bytes)
     * 4. Verify sentinel values are unchanged
     * 
     * WHY THIS IS CRITICAL:
     * - storePrice uses raw assembly with mstore
     * - Off-by-one errors in pointer arithmetic could corrupt adjacent memory
     * - This is a common source of bugs in low-level Solidity
     * 
     * THE BUG WE'RE LOOKING FOR:
     * If pointer arithmetic is wrong, mstore could write to:
     * - The wrong offset (pointer + 29 instead of pointer + 30)
     * - Out of bounds (pointer + 100)
     * - Overlapping slots
     **************************************************************************/
    
    function echidna_no_memory_corruption(
        uint256 _logPrice,
        uint256 _sqrtPrice,
        uint256 _sqrtInversePrice,
        uint256 _offset
    ) public returns (bool) {
        // Constrain inputs
        X59 logPrice = X59.wrap(int256(MIN_LOG_PRICE + (_logPrice % (MAX_LOG_PRICE - MIN_LOG_PRICE + 1))));
        X216 sqrtPrice = X216.wrap(int256(MIN_SQRT + (_sqrtPrice % (MAX_SQRT - MIN_SQRT + 1))));
        X216 sqrtInversePrice = X216.wrap(int256(MIN_SQRT + (_sqrtInversePrice % (MAX_SQRT - MIN_SQRT + 1))));
        
        // Use _offset to vary where in memory we test
        // This helps Echidna explore different memory regions
        uint256 baseOffset = 128 + (_offset % 1024); // Random offset between 128-1152
        
        // Get free memory pointer and add our random offset
        uint256 testPointer;
        assembly {
            testPointer := add(mload(0x40), baseOffset)
            // Update free memory pointer to reserve space
            mstore(0x40, add(testPointer, 256))
        }
        
        // STEP 1: Write sentinel values around the price storage area
        // Price storage uses 62 bytes starting at testPointer
        // We guard with sentinels at:
        // - testPointer - 64 (two slots before)
        // - testPointer - 32 (one slot before)
        // - testPointer + 64 (one slot after the 62-byte area)
        // - testPointer + 96 (two slots after)
        
        uint256 sentinel1 = 0xDEADBEEFDEADBEEFDEADBEEFDEADBEEFDEADBEEFDEADBEEFDEADBEEFDEADBEEF;
        uint256 sentinel2 = 0xCAFEBABECAFEBABECAFEBABECAFEBABECAFEBABECAFEBABECAFEBABECAFEBABE;
        uint256 sentinel3 = 0x1234567890ABCDEF1234567890ABCDEF1234567890ABCDEF1234567890ABCDEF;
        uint256 sentinel4 = 0xFEDCBA0987654321FEDCBA0987654321FEDCBA0987654321FEDCBA0987654321;
        
        assembly {
            mstore(sub(testPointer, 64), sentinel1)
            mstore(sub(testPointer, 32), sentinel2)
            mstore(add(testPointer, 64), sentinel3)
            mstore(add(testPointer, 96), sentinel4)
        }
        
        // STEP 2: Store price at the test location
        // This uses the raw library function, not the wrapper
        testPointer.storePrice(logPrice, sqrtPrice, sqrtInversePrice);
        
        // STEP 3: Verify all sentinel values are intact
        uint256 check1;
        uint256 check2;
        uint256 check3;
        uint256 check4;
        
        assembly {
            check1 := mload(sub(testPointer, 64))
            check2 := mload(sub(testPointer, 32))
            check3 := mload(add(testPointer, 64))
            check4 := mload(add(testPointer, 96))
        }
        
        // ASSERTION: If ANY sentinel changed, memory was corrupted!
        return (check1 == sentinel1 && 
                check2 == sentinel2 && 
                check3 == sentinel3 && 
                check4 == sentinel4);
    }
    
    /**************************************************************************
     * PROPERTY 5: copyPrice Correctness
     * 
     * EXPLANATION: Tests the copyPrice function which should copy all
     * 62 bytes from one location to another.
     **************************************************************************/
    
    function echidna_copyPrice_correct(
        uint256 _logPrice,
        uint256 _sqrtPrice,
        uint256 _sqrtInversePrice
    ) public returns (bool) {
        X59 logPrice = X59.wrap(int256(MIN_LOG_PRICE + (_logPrice % (MAX_LOG_PRICE - MIN_LOG_PRICE + 1))));
        X216 sqrtPrice = X216.wrap(int256(MIN_SQRT + (_sqrtPrice % (MAX_SQRT - MIN_SQRT + 1))));
        X216 sqrtInversePrice = X216.wrap(int256(MIN_SQRT + (_sqrtInversePrice % (MAX_SQRT - MIN_SQRT + 1))));
        
        (X59 logResult, X216 sqrtResult, X216 sqrtInverseResult) = 
            wrapper.copyPrice(logPrice, sqrtPrice, sqrtInversePrice);
        
        return (logResult == logPrice && 
                sqrtResult == sqrtPrice && 
                sqrtInverseResult == sqrtInversePrice);
    }
    
    /**************************************************************************
     * PROPERTY 6: copyPriceWithHeight Correctness
     **************************************************************************/
    
    function echidna_copyPriceWithHeight_correct(
        uint256 _height,
        uint256 _logPrice,
        uint256 _sqrtPrice,
        uint256 _sqrtInversePrice
    ) public returns (bool) {
        X15 height = X15.wrap(MIN_HEIGHT + (_height % (MAX_HEIGHT - MIN_HEIGHT + 1)));
        X59 logPrice = X59.wrap(int256(MIN_LOG_PRICE + (_logPrice % (MAX_LOG_PRICE - MIN_LOG_PRICE + 1))));
        X216 sqrtPrice = X216.wrap(int256(MIN_SQRT + (_sqrtPrice % (MAX_SQRT - MIN_SQRT + 1))));
        X216 sqrtInversePrice = X216.wrap(int256(MIN_SQRT + (_sqrtInversePrice % (MAX_SQRT - MIN_SQRT + 1))));
        
        (X15 heightResult, X59 logResult, X216 sqrtResult, X216 sqrtInverseResult) = 
            wrapper.copyPriceWithHeight(height, logPrice, sqrtPrice, sqrtInversePrice);
        
        return (heightResult == height &&
                logResult == logPrice && 
                sqrtResult == sqrtPrice && 
                sqrtInverseResult == sqrtInversePrice);
    }
}
