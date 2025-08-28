#!/usr/bin/env node
/**
 * Anchor Policy Pack Script - Hash and store policy pack on-chain
 * Usage: node scripts/anchor-policy-pack.mjs
 */

import { readFileSync } from 'fs';
import { createHash } from 'crypto';
import { ethers } from 'hardhat';
import path from 'path';

async function main() {
    console.log('🔐 Anchoring Policy Pack to Blockchain...\n');
    
    // Read and hash the policy pack
    const policyPackPath = path.join(process.cwd(), 'policy', 'policy-pack.json');
    const policyPack = readFileSync(policyPackPath);
    const sha256 = createHash('sha256').update(policyPack).digest('hex');
    const policyHash = `0x${sha256}`;
    
    console.log('📦 Policy Pack Information:');
    console.log('==========================');
    console.log(`File: ${policyPackPath}`);
    console.log(`Size: ${policyPack.length} bytes`);
    console.log(`SHA256: ${sha256}`);
    console.log(`Policy Hash: ${policyHash}\n`);
    
    // Parse policy pack for on-chain storage
    const policyData = JSON.parse(policyPack.toString());
    
    // Connect to HydroCompliance contract
    const HydroCompliance = await ethers.getContractFactory('HydroCompliance');
    const compliance = await HydroCompliance.attach(process.env.NEXT_PUBLIC_HYDRO_COMPLIANCE);
    
    console.log('🏛️  Creating Policy Pack on Blockchain...');
    
    // Create policy pack on-chain
    const tx = await compliance.createPolicyPack(
        policyHash,
        policyData.version,
        policyData.jurisdictions
    );
    
    console.log('⏳ Transaction submitted:', tx.hash);
    const receipt = await tx.wait();
    console.log('✅ Policy Pack anchored! Block:', receipt.blockNumber);
    
    // Also set as global policy in HydroTLD if available
    try {
        const HydroTLD = await ethers.getContractFactory('HydroTLD_Hardened');
        const hydroTLD = await HydroTLD.attach(process.env.NEXT_PUBLIC_HYDRO_TLD);
        
        // Check if contract has setGlobalPolicyHash function
        const setTx = await hydroTLD.setGlobalPolicyHash?.(policyHash);
        if (setTx) {
            await setTx.wait();
            console.log('✅ Global policy hash set in HydroTLD');
        }
    } catch (error) {
        console.log('ℹ️  Note: Global policy hash not set (method may not exist)');
    }
    
    console.log('\n🌊 Policy Pack Successfully Anchored!');
    console.log('=====================================');
    console.log(`Policy Hash: ${policyHash}`);
    console.log(`Version: ${policyData.version}`);
    console.log(`Effective Date: ${policyData.effectiveDate}`);
    console.log(`Jurisdictions: ${policyData.jurisdictions.join(', ')}`);
    
    console.log('\n📋 Next Steps:');
    console.log('1. Update your frontend to reference this policy hash');
    console.log('2. Pin the policy pack JSON to IPFS via Pinata');
    console.log('3. Update domain registration to use this compliance hash');
    console.log('4. Notify users of policy effective date');
    
    console.log('\n💡 Usage in Domain Registration:');
    console.log('```javascript');
    console.log('await hydroTLD.registerDomain(');
    console.log('  "premium.hydro",');
    console.log('  WaterRightsType.SPRING_SOURCE,');
    console.log('  1000000, // 1M GPD');
    console.log(`  "${policyHash}" // compliance hash`);
    console.log(');');
    console.log('```');
}

main()
    .then(() => process.exit(0))
    .catch((error) => {
        console.error('❌ Error anchoring policy pack:', error);
        process.exit(1);
    });