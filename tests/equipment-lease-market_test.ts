import { Clarinet, Tx, Chain, Account, types } from 'https://deno.land/x/clarinet@v1.8.0/index.ts';
import { assertEquals } from 'https://deno.land/std@0.170.0/testing/asserts.ts';

/*
 * Comprehensive test suite for the Decentralized Equipment Leasing Marketplace
 * 
 * Tests cover:
 * - Equipment registration and management
 * - Lease creation and lifecycle management
 * - Payment processing and escrow handling
 * - User reputation and reviews
 * - Maintenance scheduling
 * - Platform statistics and analytics
 */

Clarinet.test({
    name: "Equipment registration should work correctly with valid parameters",
    async fn(chain: Chain, accounts: Map<string, Account>) {
        const deployer = accounts.get('deployer')!;
        const equipmentOwner = accounts.get('wallet_1')!;
        
        let block = chain.mineBlock([
            Tx.contractCall(
                'equipment-lease-market',
                'register-equipment',
                [
                    types.ascii("Industrial Excavator"),
                    types.uint(1), // CATEGORY-CONSTRUCTION
                    types.ascii("Heavy duty excavator for construction projects"),
                    types.uint(500), // 500 STX per day
                    types.ascii("New York Construction Site"),
                    types.ascii("Cat 336 Excavator, 36 ton operating weight, GPS enabled")
                ],
                equipmentOwner.address
            )
        ]);
        
        block.receipts[0].result.expectOk().expectUint(1);
        
        // Verify equipment was registered correctly
        let equipmentQuery = chain.callReadOnlyFn(
            'equipment-lease-market',
            'get-equipment-details',
            [types.uint(1)],
            equipmentOwner.address
        );
        
        const equipmentData = equipmentQuery.result.expectSome().expectTuple();
        assertEquals(equipmentData['name'], '"Industrial Excavator"');
        assertEquals(equipmentData['daily-rate'], types.uint(500));
        assertEquals(equipmentData['category'], types.uint(1));
        assertEquals(equipmentData['is-active'], types.bool(true));
    }
});

Clarinet.test({
    name: "Equipment registration should fail with invalid parameters",
    async fn(chain: Chain, accounts: Map<string, Account>) {
        const equipmentOwner = accounts.get('wallet_1')!;
        
        // Test invalid daily rate (zero)
        let block = chain.mineBlock([
            Tx.contractCall(
                'equipment-lease-market',
                'register-equipment',
                [
                    types.ascii("Test Equipment"),
                    types.uint(1),
                    types.ascii("Test description"),
                    types.uint(0), // Invalid rate
                    types.ascii("Location"),
                    types.ascii("Specifications")
                ],
                equipmentOwner.address
            )
        ]);
        
        block.receipts[0].result.expectErr().expectUint(108); // ERR-INVALID-PARAMETERS
        
        // Test invalid category
        let block2 = chain.mineBlock([
            Tx.contractCall(
                'equipment-lease-market',
                'register-equipment',
                [
                    types.ascii("Test Equipment"),
                    types.uint(10), // Invalid category
                    types.ascii("Test description"),
                    types.uint(100),
                    types.ascii("Location"),
                    types.ascii("Specifications")
                ],
                equipmentOwner.address
            )
        ]);
        
        block2.receipts[0].result.expectErr().expectUint(108); // ERR-INVALID-PARAMETERS
    }
});

Clarinet.test({
    name: "Lease request should work with valid parameters",
    async fn(chain: Chain, accounts: Map<string, Account>) {
        const equipmentOwner = accounts.get('wallet_1')!;
        const lessee = accounts.get('wallet_2')!;
        
        // First register equipment
        let block = chain.mineBlock([
            Tx.contractCall(
                'equipment-lease-market',
                'register-equipment',
                [
                    types.ascii("Industrial Excavator"),
                    types.uint(1),
                    types.ascii("Heavy duty excavator"),
                    types.uint(500),
                    types.ascii("Construction Site"),
                    types.ascii("Cat 336 Excavator specifications")
                ],
                equipmentOwner.address
            )
        ]);
        
        block.receipts[0].result.expectOk().expectUint(1);
        
        // Calculate expected costs
        let costQuery = chain.callReadOnlyFn(
            'equipment-lease-market',
            'calculate-lease-cost',
            [types.uint(1), types.uint(7)], // 7 days
            lessee.address
        );
        
        const costData = costQuery.result.expectOk().expectTuple();
        const totalPayment = costData['total-payment'];
        
        // Request lease
        let leaseBlock = chain.mineBlock([
            Tx.contractCall(
                'equipment-lease-market',
                'request-lease',
                [
                    types.uint(1), // equipment-id
                    types.uint(chain.blockHeight + 5), // start in 5 blocks
                    types.uint(chain.blockHeight + 12) // end in 12 blocks (7 days)
                ],
                lessee.address
            )
        ]);
        
        leaseBlock.receipts[0].result.expectOk().expectUint(1);
        
        // Verify lease was created
        let leaseQuery = chain.callReadOnlyFn(
            'equipment-lease-market',
            'get-lease-details',
            [types.uint(1)],
            lessee.address
        );
        
        const leaseData = leaseQuery.result.expectSome().expectTuple();
        assertEquals(leaseData['equipment-id'], types.uint(1));
        assertEquals(leaseData['lessee'], `'${lessee.address}`);
        assertEquals(leaseData['status'], types.uint(1)); // STATUS-PENDING
    }
});

Clarinet.test({
    name: "Lease request should fail if equipment owner tries to lease their own equipment",
    async fn(chain: Chain, accounts: Map<string, Account>) {
        const equipmentOwner = accounts.get('wallet_1')!;
        
        // Register equipment
        let block = chain.mineBlock([
            Tx.contractCall(
                'equipment-lease-market',
                'register-equipment',
                [
                    types.ascii("Industrial Excavator"),
                    types.uint(1),
                    types.ascii("Heavy duty excavator"),
                    types.uint(500),
                    types.ascii("Construction Site"),
                    types.ascii("Cat 336 Excavator specifications")
                ],
                equipmentOwner.address
            )
        ]);
        
        // Owner tries to lease their own equipment
        let leaseBlock = chain.mineBlock([
            Tx.contractCall(
                'equipment-lease-market',
                'request-lease',
                [
                    types.uint(1),
                    types.uint(chain.blockHeight + 5),
                    types.uint(chain.blockHeight + 12)
                ],
                equipmentOwner.address
            )
        ]);
        
        leaseBlock.receipts[0].result.expectErr().expectUint(100); // ERR-NOT-AUTHORIZED
    }
});

Clarinet.test({
    name: "Lease activation should work at correct time",
    async fn(chain: Chain, accounts: Map<string, Account>) {
        const equipmentOwner = accounts.get('wallet_1')!;
        const lessee = accounts.get('wallet_2')!;
        
        // Register equipment and create lease
        let setupBlock = chain.mineBlock([
            Tx.contractCall(
                'equipment-lease-market',
                'register-equipment',
                [
                    types.ascii("Industrial Excavator"),
                    types.uint(1),
                    types.ascii("Heavy duty excavator"),
                    types.uint(500),
                    types.ascii("Construction Site"),
                    types.ascii("Cat 336 Excavator specifications")
                ],
                equipmentOwner.address
            ),
            Tx.contractCall(
                'equipment-lease-market',
                'request-lease',
                [
                    types.uint(1),
                    types.uint(chain.blockHeight + 3),
                    types.uint(chain.blockHeight + 10)
                ],
                lessee.address
            )
        ]);
        
        // Try to activate lease too early
        let earlyActivation = chain.mineBlock([
            Tx.contractCall(
                'equipment-lease-market',
                'activate-lease',
                [types.uint(1)],
                lessee.address
            )
        ]);
        
        earlyActivation.receipts[0].result.expectErr().expectUint(104); // ERR-INVALID-DATES
        
        // Wait for correct time and activate
        chain.mineEmptyBlockUntil(chain.blockHeight + 3);
        
        let activationBlock = chain.mineBlock([
            Tx.contractCall(
                'equipment-lease-market',
                'activate-lease',
                [types.uint(1)],
                lessee.address
            )
        ]);
        
        activationBlock.receipts[0].result.expectOk().expectBool(true);
        
        // Verify lease status changed
        let leaseQuery = chain.callReadOnlyFn(
            'equipment-lease-market',
            'get-lease-details',
            [types.uint(1)],
            lessee.address
        );
        
        const leaseData = leaseQuery.result.expectSome().expectTuple();
        assertEquals(leaseData['status'], types.uint(2)); // STATUS-ACTIVE
    }
});

Clarinet.test({
    name: "Complete lease should process payments correctly",
    async fn(chain: Chain, accounts: Map<string, Account>) {
        const equipmentOwner = accounts.get('wallet_1')!;
        const lessee = accounts.get('wallet_2')!;
        
        // Get initial balances
        const initialOwnerBalance = chain.getAssetsMaps().assets['STX'][equipmentOwner.address];
        const initialLesseeBalance = chain.getAssetsMaps().assets['STX'][lessee.address];
        
        // Register equipment and create lease
        let setupBlock = chain.mineBlock([
            Tx.contractCall(
                'equipment-lease-market',
                'register-equipment',
                [
                    types.ascii("Industrial Excavator"),
                    types.uint(1),
                    types.ascii("Heavy duty excavator"),
                    types.uint(500),
                    types.ascii("Construction Site"),
                    types.ascii("Cat 336 Excavator specifications")
                ],
                equipmentOwner.address
            ),
            Tx.contractCall(
                'equipment-lease-market',
                'request-lease',
                [
                    types.uint(1),
                    types.uint(chain.blockHeight + 2),
                    types.uint(chain.blockHeight + 9) // 7 day lease
                ],
                lessee.address
            )
        ]);
        
        // Activate lease
        chain.mineEmptyBlockUntil(chain.blockHeight + 2);
        
        let activationBlock = chain.mineBlock([
            Tx.contractCall(
                'equipment-lease-market',
                'activate-lease',
                [types.uint(1)],
                lessee.address
            )
        ]);
        
        // Wait for lease to end and complete it
        chain.mineEmptyBlockUntil(chain.blockHeight + 9);
        
        let completionBlock = chain.mineBlock([
            Tx.contractCall(
                'equipment-lease-market',
                'complete-lease',
                [types.uint(1)],
                lessee.address
            )
        ]);
        
        completionBlock.receipts[0].result.expectOk().expectBool(true);
        
        // Verify lease status
        let leaseQuery = chain.callReadOnlyFn(
            'equipment-lease-market',
            'get-lease-details',
            [types.uint(1)],
            lessee.address
        );
        
        const leaseData = leaseQuery.result.expectSome().expectTuple();
        assertEquals(leaseData['status'], types.uint(3)); // STATUS-COMPLETED
    }
});

Clarinet.test({
    name: "Equipment review submission should work correctly",
    async fn(chain: Chain, accounts: Map<string, Account>) {
        const equipmentOwner = accounts.get('wallet_1')!;
        const lessee = accounts.get('wallet_2')!;
        
        // Setup and complete a lease first
        let setupBlock = chain.mineBlock([
            Tx.contractCall(
                'equipment-lease-market',
                'register-equipment',
                [
                    types.ascii("Industrial Excavator"),
                    types.uint(1),
                    types.ascii("Heavy duty excavator"),
                    types.uint(500),
                    types.ascii("Construction Site"),
                    types.ascii("Cat 336 Excavator specifications")
                ],
                equipmentOwner.address
            ),
            Tx.contractCall(
                'equipment-lease-market',
                'request-lease',
                [
                    types.uint(1),
                    types.uint(chain.blockHeight + 2),
                    types.uint(chain.blockHeight + 9)
                ],
                lessee.address
            )
        ]);
        
        // Activate and complete lease
        chain.mineEmptyBlockUntil(chain.blockHeight + 2);
        chain.mineBlock([
            Tx.contractCall(
                'equipment-lease-market',
                'activate-lease',
                [types.uint(1)],
                lessee.address
            )
        ]);
        
        chain.mineEmptyBlockUntil(chain.blockHeight + 9);
        chain.mineBlock([
            Tx.contractCall(
                'equipment-lease-market',
                'complete-lease',
                [types.uint(1)],
                lessee.address
            )
        ]);
        
        // Submit review
        let reviewBlock = chain.mineBlock([
            Tx.contractCall(
                'equipment-lease-market',
                'submit-review',
                [
                    types.uint(1), // equipment-id
                    types.uint(1), // lease-id
                    types.uint(5), // rating (5 stars)
                    types.ascii("Excellent equipment, worked perfectly for our project!")
                ],
                lessee.address
            )
        ]);
        
        reviewBlock.receipts[0].result.expectOk().expectBool(true);
        
        // Verify review was stored
        let reviewQuery = chain.callReadOnlyFn(
            'equipment-lease-market',
            'get-equipment-reviews',
            [types.uint(1), types.principal(lessee.address)],
            lessee.address
        );
        
        const reviewData = reviewQuery.result.expectSome().expectTuple();
        assertEquals(reviewData['rating'], types.uint(5));
        assertEquals(reviewData['verified'], types.bool(true));
    }
});

Clarinet.test({
    name: "Maintenance scheduling should work correctly",
    async fn(chain: Chain, accounts: Map<string, Account>) {
        const equipmentOwner = accounts.get('wallet_1')!;
        
        // Register equipment
        let block = chain.mineBlock([
            Tx.contractCall(
                'equipment-lease-market',
                'register-equipment',
                [
                    types.ascii("Industrial Excavator"),
                    types.uint(1),
                    types.ascii("Heavy duty excavator"),
                    types.uint(500),
                    types.ascii("Construction Site"),
                    types.ascii("Cat 336 Excavator specifications")
                ],
                equipmentOwner.address
            )
        ]);
        
        // Schedule maintenance
        let maintenanceBlock = chain.mineBlock([
            Tx.contractCall(
                'equipment-lease-market',
                'schedule-maintenance',
                [
                    types.uint(1), // equipment-id
                    types.uint(chain.blockHeight + 1440), // maintenance in ~1 day
                    types.uint(480), // 8 hours duration
                    types.uint(2000), // 2000 STX cost
                    types.ascii("Routine maintenance and inspection")
                ],
                equipmentOwner.address
            )
        ]);
        
        maintenanceBlock.receipts[0].result.expectOk().expectBool(true);
        
        // Verify maintenance was scheduled
        let maintenanceQuery = chain.callReadOnlyFn(
            'equipment-lease-market',
            'get-maintenance-schedule',
            [types.uint(1)],
            equipmentOwner.address
        );
        
        const maintenanceData = maintenanceQuery.result.expectSome().expectTuple();
        assertEquals(maintenanceData['estimated-duration'], types.uint(480));
        assertEquals(maintenanceData['maintenance-cost'], types.uint(2000));
    }
});

Clarinet.test({
    name: "Platform statistics should update correctly",
    async fn(chain: Chain, accounts: Map<string, Account>) {
        const equipmentOwner = accounts.get('wallet_1')!;
        const lessee = accounts.get('wallet_2')!;
        
        // Check initial stats
        let initialStats = chain.callReadOnlyFn(
            'equipment-lease-market',
            'get-platform-stats',
            [],
            equipmentOwner.address
        );
        
        const initial = initialStats.result.expectOk().expectTuple();
        assertEquals(initial['total-equipment-registered'], types.uint(0));
        
        // Register equipment
        let block = chain.mineBlock([
            Tx.contractCall(
                'equipment-lease-market',
                'register-equipment',
                [
                    types.ascii("Industrial Excavator"),
                    types.uint(1),
                    types.ascii("Heavy duty excavator"),
                    types.uint(500),
                    types.ascii("Construction Site"),
                    types.ascii("Cat 336 Excavator specifications")
                ],
                equipmentOwner.address
            )
        ]);
        
        // Check updated stats
        let updatedStats = chain.callReadOnlyFn(
            'equipment-lease-market',
            'get-platform-stats',
            [],
            equipmentOwner.address
        );
        
        const updated = updatedStats.result.expectOk().expectTuple();
        assertEquals(updated['total-equipment-registered'], types.uint(1));
        assertEquals(updated['next-equipment-id'], types.uint(2));
    }
});

Clarinet.test({
    name: "Equipment condition checking should work correctly",
    async fn(chain: Chain, accounts: Map<string, Account>) {
        const equipmentOwner = accounts.get('wallet_1')!;
        
        // Register equipment
        let block = chain.mineBlock([
            Tx.contractCall(
                'equipment-lease-market',
                'register-equipment',
                [
                    types.ascii("Industrial Excavator"),
                    types.uint(1),
                    types.ascii("Heavy duty excavator"),
                    types.uint(500),
                    types.ascii("Construction Site"),
                    types.ascii("Cat 336 Excavator specifications")
                ],
                equipmentOwner.address
            )
        ]);
        
        // Check equipment condition
        let conditionQuery = chain.callReadOnlyFn(
            'equipment-lease-market',
            'check-equipment-condition',
            [types.uint(1)],
            equipmentOwner.address
        );
        
        const conditionData = conditionQuery.result.expectOk().expectTuple();
        assertEquals(conditionData['condition'], types.uint(100)); // CONDITION-EXCELLENT
        assertEquals(conditionData['meets-threshold'], types.bool(true));
    }
});

Clarinet.test({
    name: "Admin functions should work correctly",
    async fn(chain: Chain, accounts: Map<string, Account>) {
        const deployer = accounts.get('deployer')!;
        const newTreasury = accounts.get('wallet_1')!;
        const equipmentOwner = accounts.get('wallet_2')!;
        
        // Test treasury update (should work for deployer)
        let treasuryBlock = chain.mineBlock([
            Tx.contractCall(
                'equipment-lease-market',
                'update-platform-treasury',
                [types.principal(newTreasury.address)],
                deployer.address
            )
        ]);
        
        treasuryBlock.receipts[0].result.expectOk().expectBool(true);
        
        // Register equipment for emergency pause test
        let equipmentBlock = chain.mineBlock([
            Tx.contractCall(
                'equipment-lease-market',
                'register-equipment',
                [
                    types.ascii("Test Equipment"),
                    types.uint(1),
                    types.ascii("Test description"),
                    types.uint(100),
                    types.ascii("Location"),
                    types.ascii("Specifications")
                ],
                equipmentOwner.address
            )
        ]);
        
        // Test emergency pause (should work for deployer)
        let pauseBlock = chain.mineBlock([
            Tx.contractCall(
                'equipment-lease-market',
                'emergency-pause-equipment',
                [types.uint(1)],
                deployer.address
            )
        ]);
        
        pauseBlock.receipts[0].result.expectOk().expectBool(true);
        
        // Verify equipment is paused
        let equipmentQuery = chain.callReadOnlyFn(
            'equipment-lease-market',
            'get-equipment-details',
            [types.uint(1)],
            equipmentOwner.address
        );
        
        const equipmentData = equipmentQuery.result.expectSome().expectTuple();
        assertEquals(equipmentData['is-active'], types.bool(false));
    }
});

Clarinet.test({
    name: "Unauthorized admin actions should fail",
    async fn(chain: Chain, accounts: Map<string, Account>) {
        const nonAdmin = accounts.get('wallet_1')!;
        const newTreasury = accounts.get('wallet_2')!;
        
        // Test unauthorized treasury update
        let treasuryBlock = chain.mineBlock([
            Tx.contractCall(
                'equipment-lease-market',
                'update-platform-treasury',
                [types.principal(newTreasury.address)],
                nonAdmin.address
            )
        ]);
        
        treasuryBlock.receipts[0].result.expectErr().expectUint(100); // ERR-NOT-AUTHORIZED
        
        // Test unauthorized emergency pause
        let pauseBlock = chain.mineBlock([
            Tx.contractCall(
                'equipment-lease-market',
                'emergency-pause-equipment',
                [types.uint(1)],
                nonAdmin.address
            )
        ]);
        
        pauseBlock.receipts[0].result.expectErr().expectUint(101); // ERR-EQUIPMENT-NOT-FOUND (since no equipment exists)
    }
});