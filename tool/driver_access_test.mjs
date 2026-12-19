import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {pathToFileURL} from 'node:url';
const {PGlite} = await import(pathToFileURL(process.argv[2]).href);
const db = new PGlite();
const id = "'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'";
await db.exec(`
 create role anon; create role authenticated;
 create schema auth;
 create function auth.uid() returns uuid language sql as $$ select ${id}::uuid $$;
 create function is_admin() returns boolean language sql as $$ select current_setting('test.admin')='yes' $$;
 set test.admin='yes';
 set timezone='America/Argentina/Jujuy';
 create table profiles(id uuid primary key, role text, is_approved boolean, approved_until timestamptz,
   account_suspended_until timestamptz, deletion_requested_at timestamptz, phone_verified_at timestamptz,
   licencia_expiration date,seguro_expiration date,vtv_expiration date,updated_at timestamptz,
   suspension_reason text,account_suspension_reason text,full_name text,name text,email text,phone text,
   vehicle_info text,plate text,taxi_number text);
 create table driver_documents(driver_id uuid,document_type text,status text,storage_path text,expires_at date);
 create table system_settings(key text,boolean_value boolean);
 create table driver_messages(driver_id uuid,title text,body text,message_type text,created_at timestamptz default now());
 insert into profiles(id,role) values(${id},'driver');
 insert into driver_documents select ${id},t,'pending',t,current_date+60
 from unnest(array['dni_front','dni_back','license','insurance','vtv']) t;
`);
const sql = async name => readFile(new URL('../supabase/'+name+'.sql',import.meta.url),'utf8');
const original = await sql('production_functionality');
await db.exec(original.slice(0,original.indexOf('grant execute on function public.refresh_driver_compliance')));
const migration = await sql('driver_approval_validity');
await db.exec(migration);
await db.exec(migration);
const value = async expr => (await db.query('select '+expr+' as result')).rows[0].result;
const approve = () => db.query(`select review_driver(${id},true,90)`);
const eligible = () => value(`driver_is_operational(${id})`);
assert.equal(await eligible(),false);
await approve();
assert.equal(await eligible(),true);
assert.equal(await value('(select approved_until<=now()+interval \'30 days\' from profiles)'),true);
assert.equal((await value('admin_driver_directory()')).operational,true);
await db.query(`select review_driver(${id},false,30)`);
assert.equal(await eligible(),false);
assert.equal(await value("(select count(*)::int from driver_documents where status='approved')"),5);
await db.exec("set test.admin='no'");
await assert.rejects(approve,/administrativo/);
await assert.rejects(value('admin_driver_directory()'),/administrativo/);
await db.exec("set test.admin='yes'; update profiles set account_suspended_until=now()+interval '1 day'");
await assert.rejects(approve,/suspendida/);
await db.exec('update profiles set account_suspended_until=null');
for (const type of ['license','vtv','insurance']) {
  const update = field => db.exec(`update driver_documents set ${field} where document_type='${type}'`);
  await update('expires_at=current_date');
  await approve();
  assert.equal(await eligible(),true);
  assert.equal(await value('(select approved_until=(current_date+1)::timestamptz from profiles)'),true);
  await update('expires_at=current_date-1');
  assert.equal(await eligible(),false);
  assert.equal(await value(`refresh_driver_compliance(${id},true)`),false);
  await assert.rejects(approve,/archivos/);
  await update("expires_at=null,status='pending'");
  await assert.rejects(approve,/archivos/);
  await update("expires_at=current_date+60,status='pending'");
}
await db.exec("update driver_documents set status='rejected' where document_type='dni_front'");
await assert.rejects(approve,/archivos/);
await db.exec("delete from driver_documents where document_type='dni_front'");
await assert.rejects(approve,/archivos/);
await db.close();
console.log('Controles de habilitación OK');
