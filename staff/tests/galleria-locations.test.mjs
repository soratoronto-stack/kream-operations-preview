import test from 'node:test';import assert from 'node:assert/strict';
import {allowedGalleriaLocations,galleriaDrafts} from '../galleria-locations.mjs';
test('Galleria destinations follow existing workplace permissions',()=>{
 for(const role of ['owner','factory'])assert.equal(allowedGalleriaLocations({active:true,role}).length,2);
 assert.deepEqual(allowedGalleriaLocations({active:true,role:'employee',store_ids:['galleria-yorkmills']}).map(s=>s.id),['galleria-yorkmills']);
 assert.equal(allowedGalleriaLocations({active:true,role:'employee',store_ids:['finch']}).length,0);
 assert.equal(allowedGalleriaLocations({active:true,role:'owner',access_blocked:true}).length,0);
});
test('quantities and notes are isolated by both destination and dispatch date',()=>{
 const drafts=galleriaDrafts(),a=drafts.get('galleria-ktown','2026-12-14');a.quantities.tea=5;a.note='K-Town only';
 assert.deepEqual(drafts.get('galleria-yorkmills','2026-12-14'),{quantities:{},note:''});
 assert.deepEqual(drafts.get('galleria-ktown','2026-12-13'),{quantities:{},note:''});
 drafts.clear('galleria-yorkmills','2026-12-14');assert.equal(drafts.get('galleria-ktown','2026-12-14').quantities.tea,5);
 drafts.clear('galleria-ktown','2026-12-14');assert.deepEqual(drafts.get('galleria-ktown','2026-12-14'),{quantities:{},note:''});
});
