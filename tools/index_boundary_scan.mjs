import { runScan } from './architecture-scan.mjs';
runScan(['index', 'layer', 'composition'],
  Boolean(process.env.CI) || !process.argv.includes('--report') || process.argv.includes('--strict'));
