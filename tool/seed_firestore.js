// DEPRECATED. This script used to write demo catalog data to the live
// project through the unauthenticated Firestore REST API with the app's API
// key. That only worked while the database was open, and it wrote to the old
// single-store paths (Categories, Products at the root).
//
// Use the Admin SDK seed of tool/admin instead (business-scoped paths,
// project guard, dry run, emulator-first):
//
//   cd tool\admin
//   node admin.js seed --business babli --project <id> [--dry-run]
//   node admin.js seed --business acme --tenant-id <tenant id> --project <id>
//
// See tool/admin/README.md, "Seed demo data".

console.error([
  'tool/seed_firestore.js is deprecated and does nothing.',
  'Use the Admin SDK seed instead:',
  '  cd tool/admin',
  '  node admin.js seed --business babli --project <id> --dry-run',
  'See tool/admin/README.md ("Seed demo data").',
].join('\n'));
process.exit(1);
