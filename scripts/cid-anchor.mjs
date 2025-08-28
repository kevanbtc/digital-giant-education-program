#!/usr/bin/env node
/**
 * CID Anchor Script - Generate secure hashes for IPFS content
 * Usage: node scripts/cid-anchor.mjs [file-path]
 */

import { createHash } from 'crypto';
import { readFileSync, statSync } from 'fs';
import { fileURLToPath } from 'url';
import { dirname, basename } from 'path';

const __filename = fileURLToPath(import.meta.url);
const __dirname = dirname(__filename);

function generateAnchor(filePath) {
    try {
        // Read file and get stats
        const content = readFileSync(filePath);
        const stats = statSync(filePath);
        
        // Generate multiple hashes for security
        const sha256 = createHash('sha256').update(content).digest('hex');
        const sha512 = createHash('sha512').update(content).digest('hex');
        const blake2b = createHash('blake2b512').update(content).digest('hex');
        
        // Generate content metadata
        const metadata = {
            file: basename(filePath),
            path: filePath,
            size: stats.size,
            created: stats.birthtime.toISOString(),
            modified: stats.mtime.toISOString(),
            timestamp: new Date().toISOString(),
            hashes: {
                sha256,
                sha512,
                blake2b
            },
            // Generate a composite hash for the compliance system
            complianceHash: createHash('sha256')
                .update(JSON.stringify({
                    content: sha256,
                    size: stats.size,
                    timestamp: new Date().toISOString()
                }))
                .digest('hex')
        };
        
        return metadata;
        
    } catch (error) {
        throw new Error(`Failed to process file ${filePath}: ${error.message}`);
    }
}

function generatePolicyPack(documents) {
    // Create a comprehensive policy pack hash from multiple documents
    const combinedContent = documents.map(doc => doc.hashes.sha256).join('');
    const policyPackHash = createHash('sha256').update(combinedContent).digest('hex');
    
    return {
        policyPackHash: `0x${policyPackHash}`,
        version: '1.0.0',
        effectiveDate: new Date().toISOString(),
        documents: documents.map(doc => ({
            name: doc.file,
            sha256: doc.hashes.sha256,
            size: doc.size
        })),
        jurisdiction: 'US', // Default - should be specified per use case
        complianceLevel: 'INSTITUTIONAL' // For premium water rights
    };
}

function displayResults(anchor) {
    console.log('\n🔐 IPFS Content Anchor Generated');
    console.log('================================');
    console.log(`File: ${anchor.file}`);
    console.log(`Size: ${anchor.size} bytes`);
    console.log(`Modified: ${anchor.modified}`);
    
    console.log('\n📋 Hash Values:');
    console.log(`SHA256:    ${anchor.hashes.sha256}`);
    console.log(`SHA512:    ${anchor.hashes.sha512.substring(0, 64)}...`);
    console.log(`BLAKE2B:   ${anchor.hashes.blake2b.substring(0, 64)}...`);
    
    console.log('\n🏛️  For Smart Contract:');
    console.log(`Compliance Hash: 0x${anchor.complianceHash}`);
    
    console.log('\n📝 Next Steps:');
    console.log('1. Pin this file to IPFS via Pinata');
    console.log('2. Record the IPFS CID (Content Identifier)');
    console.log('3. Use the compliance hash in your domain registration');
    console.log('4. Store both CID and hash for verification');
    
    console.log('\n💡 Example Usage:');
    console.log('```solidity');
    console.log('registerDomain(');
    console.log('  "premium.hydro",');
    console.log('  WaterRightsType.SPRING_SOURCE,');
    console.log('  1000000, // 1M GPD allocation');
    console.log(`  0x${anchor.complianceHash} // compliance hash`);
    console.log(');');
    console.log('```');
}

function displayPolicyPack(policyPack) {
    console.log('\n📦 Policy Pack Generated');
    console.log('========================');
    console.log(`Policy Hash: ${policyPack.policyPackHash}`);
    console.log(`Version: ${policyPack.version}`);
    console.log(`Effective: ${policyPack.effectiveDate}`);
    console.log(`Jurisdiction: ${policyPack.jurisdiction}`);
    console.log(`Compliance Level: ${policyPack.complianceLevel}`);
    
    console.log('\n📄 Included Documents:');
    policyPack.documents.forEach((doc, index) => {
        console.log(`${index + 1}. ${doc.name} (${doc.size} bytes)`);
        console.log(`   SHA256: ${doc.sha256}`);
    });
    
    console.log('\n🏛️  For Smart Contract:');
    console.log('```solidity');
    console.log('createPolicyPack(');
    console.log(`  ${policyPack.policyPackHash},`);
    console.log(`  "${policyPack.version}",`);
    console.log(`  ["${policyPack.jurisdiction}"]`);
    console.log(');');
    console.log('```');
}

// Main execution
async function main() {
    const args = process.argv.slice(2);
    
    if (args.length === 0) {
        console.log('📋 CID Anchor Tool - Secure IPFS Content Hashing');
        console.log('================================================');
        console.log('');
        console.log('Usage:');
        console.log('  node scripts/cid-anchor.mjs <file-path>          # Single file');
        console.log('  node scripts/cid-anchor.mjs file1.pdf file2.pdf # Policy pack');
        console.log('');
        console.log('Examples:');
        console.log('  node scripts/cid-anchor.mjs water-rights-permit.pdf');
        console.log('  node scripts/cid-anchor.mjs terms.pdf privacy.pdf compliance.pdf');
        console.log('');
        console.log('🌊 Part of the .hydro water rights platform');
        process.exit(0);
    }
    
    try {
        if (args.length === 1) {
            // Single file anchoring
            const anchor = generateAnchor(args[0]);
            displayResults(anchor);
            
            // Save to JSON for later reference
            const outputFile = `${args[0]}.anchor.json`;
            import('fs').then(fs => {
                fs.writeFileSync(outputFile, JSON.stringify(anchor, null, 2));
                console.log(`\n💾 Anchor data saved to: ${outputFile}`);
            });
            
        } else {
            // Multi-file policy pack
            console.log(`\n🔍 Processing ${args.length} files for policy pack...`);
            const anchors = [];
            
            for (const filePath of args) {
                console.log(`Processing: ${basename(filePath)}`);
                const anchor = generateAnchor(filePath);
                anchors.push(anchor);
            }
            
            const policyPack = generatePolicyPack(anchors);
            displayPolicyPack(policyPack);
            
            // Save policy pack
            const outputFile = 'policy-pack.json';
            import('fs').then(fs => {
                fs.writeFileSync(outputFile, JSON.stringify({
                    policyPack,
                    documents: anchors
                }, null, 2));
                console.log(`\n💾 Policy pack saved to: ${outputFile}`);
            });
        }
        
        console.log('\n✅ Content anchoring complete!');
        
    } catch (error) {
        console.error('\n❌ Error:', error.message);
        process.exit(1);
    }
}

// Water rights specific templates
const WATER_RIGHTS_TEMPLATES = {
    springSource: {
        type: 'SPRING_SOURCE',
        requiredDocs: ['source-survey.pdf', 'quality-analysis.pdf', 'flow-study.pdf', 'environmental-impact.pdf'],
        tier: 5,
        price: '500000 ether'
    },
    surfaceWater: {
        type: 'SURFACE_WATER', 
        requiredDocs: ['water-permit.pdf', 'priority-certificate.pdf', 'usage-plan.pdf'],
        tier: 4,
        price: '250000 ether'
    },
    groundwater: {
        type: 'GROUNDWATER',
        requiredDocs: ['well-permit.pdf', 'sustainability-study.pdf', 'extraction-plan.pdf'],
        tier: 3,
        price: '100000 ether'
    }
};

// Export for use in other scripts
export { generateAnchor, generatePolicyPack, WATER_RIGHTS_TEMPLATES };

// Run if called directly
if (import.meta.url === `file://${process.argv[1]}`) {
    main();
}