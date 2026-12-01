-- ฐานข้อมูลระบบตรวจสอบยอดค่าใช้จ่ายโทรศัพท์ (Supabase / PostgreSQL)
-- รันไฟล์นี้ใน Supabase > SQL Editor ครั้งเดียว
-- ผู้ใช้ทั่วไป: ค้นหาบิลทีละเบอร์ผ่าน lookup_bills
-- ผู้ดูแล: เข้าด้วย "รหัสผู้ดูแล" (ไม่ใช้อีเมล) ทุกคำสั่ง admin_* ตรวจรหัสก่อนทำงาน
--          ตารางทุกตารางเปิด RLS และไม่มี policy จึงอ่าน/เขียนตรงจากแอปไม่ได้

create extension if not exists pgcrypto with schema extensions;

-- ลูกค้า (เบอร์โทร 10 หลัก)
create table public.customers (
  phone        text primary key check (phone ~ '^0[0-9]{9}$'),
  name         text not null,
  package      text not null default 'รายเดือน',
  monthly_fee  numeric not null default 0 check (monthly_fee >= 0),
  created_at   timestamptz not null default now()
);

-- บิลรายเดือน: 1 เบอร์ มีได้ 1 บิลต่อเดือน, paid_at ว่าง = ยังไม่จ่าย
create table public.bills (
  id          bigint generated always as identity primary key,
  phone       text not null references public.customers(phone) on update cascade on delete cascade,
  bill_month  date not null check (extract(day from bill_month) = 1),
  amount      numeric not null check (amount >= 0),
  due_date    date not null,
  paid_at     timestamptz,
  created_at  timestamptz not null default now(),
  unique (phone, bill_month)
);
create index bills_phone_idx on public.bills(phone);

alter table public.customers enable row level security;
alter table public.bills enable row level security;

-- รหัสผู้ดูแล (เก็บแบบ hash เท่านั้น) และบันทึกการใส่รหัสผิด
create table public.admin_settings (
  id         int primary key default 1 check (id = 1),
  code_hash  text not null,
  updated_at timestamptz not null default now()
);
create table public.admin_login_failures (
  id bigint generated always as identity primary key,
  at timestamptz not null default now()
);
alter table public.admin_settings enable row level security;
alter table public.admin_login_failures enable row level security;

-- ฝั่งผู้ใช้เห็นชื่อแบบย่อนามสกุล (เช่น "ปิติ ย.") กันคนสุ่มเบอร์เพื่อดูชื่อเต็มของคนอื่น
create or replace function public.mask_name(p_name text)
returns text
language sql immutable
as $$
  select case
    when position(' ' in trim(p_name)) = 0 then trim(p_name)
    else split_part(trim(p_name), ' ', 1) || ' ' || left(trim(substr(trim(p_name), position(' ' in trim(p_name)) + 1)), 1) || '.'
  end;
$$;

-- ฝั่งผู้ใช้: ค้นหาด้วยเบอร์ได้ทีละเบอร์ ดูรายชื่อทั้งหมดไม่ได้
create or replace function public.lookup_bills(p_phone text)
returns json
language sql stable security definer set search_path = public
as $$
  select case when c.phone is null then json_build_object('found', false)
  else json_build_object(
    'found', true,
    'phone', c.phone,
    'name', public.mask_name(c.name),
    'package', c.package,
    'monthly_fee', c.monthly_fee,
    'bills', coalesce((
      select json_agg(json_build_object(
        'id', b.id, 'bill_month', b.bill_month, 'amount', b.amount,
        'due_date', b.due_date, 'paid_at', b.paid_at) order by b.bill_month desc)
      from public.bills b where b.phone = c.phone), '[]'::json)
  ) end
  from (select 1) x
  left join public.customers c on c.phone = regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g');
$$;

-- ── ระบบรหัสผู้ดูแล ──
create or replace function public._code_ok(p_code text)
returns boolean
language sql stable security definer set search_path = public, extensions
as $$
  select exists (select 1 from public.admin_settings s
                 where s.code_hash = extensions.crypt(coalesce(p_code, ''), s.code_hash));
$$;

create or replace function public._require_admin(p_code text)
returns void
language plpgsql stable security definer set search_path = public
as $$
begin
  if not public._code_ok(p_code) then
    raise exception 'รหัสผู้ดูแลไม่ถูกต้อง' using errcode = '28P01';
  end if;
end;
$$;

-- ตั้งรหัสแล้วหรือยัง
create or replace function public.admin_status()
returns json language sql stable security definer set search_path = public
as $$ select json_build_object('has_code', exists (select 1 from public.admin_settings)); $$;

-- ตั้งรหัสครั้งแรก (ทำได้ครั้งเดียว ตอนยังไม่มีรหัส)
create or replace function public.admin_setup(p_code text)
returns boolean language plpgsql security definer set search_path = public, extensions
as $$
begin
  if exists (select 1 from public.admin_settings) then
    raise exception 'ตั้งรหัสไปแล้ว';
  end if;
  if length(coalesce(p_code, '')) < 6 then
    raise exception 'รหัสต้องมีอย่างน้อย 6 ตัวอักษร';
  end if;
  insert into public.admin_settings (id, code_hash) values (1, extensions.crypt(p_code, extensions.gen_salt('bf')));
  return true;
end;
$$;

-- เข้าสู่ระบบ: ผิดเกิน 10 ครั้งใน 10 นาที ระบบล็อกชั่วคราว
create or replace function public.admin_login(p_code text)
returns json language plpgsql security definer set search_path = public
as $$
begin
  if (select count(*) from public.admin_login_failures where at > now() - interval '10 minutes') >= 10 then
    return json_build_object('ok', false, 'locked', true);
  end if;
  if public._code_ok(p_code) then
    return json_build_object('ok', true);
  end if;
  insert into public.admin_login_failures default values;
  delete from public.admin_login_failures where at < now() - interval '1 day';
  return json_build_object('ok', false, 'locked', false);
end;
$$;

create or replace function public.admin_change_code(p_code text, p_new_code text)
returns boolean language plpgsql security definer set search_path = public, extensions
as $$
begin
  perform public._require_admin(p_code);
  if length(coalesce(p_new_code, '')) < 6 then
    raise exception 'รหัสใหม่ต้องมีอย่างน้อย 6 ตัวอักษร';
  end if;
  update public.admin_settings set code_hash = extensions.crypt(p_new_code, extensions.gen_salt('bf')), updated_at = now() where id = 1;
  return true;
end;
$$;

-- ── อ่านข้อมูล ──
create or replace function public.admin_customers(p_code text)
returns json language plpgsql stable security definer set search_path = public
as $$
begin
  perform public._require_admin(p_code);
  return coalesce((select json_agg(row_to_json(c) order by c.phone) from public.customers c), '[]'::json);
end;
$$;

create or replace function public.admin_bills(p_code text, p_phone text default null, p_month date default null, p_unpaid_only boolean default false)
returns json language plpgsql stable security definer set search_path = public
as $$
begin
  perform public._require_admin(p_code);
  return coalesce((
    select json_agg(json_build_object(
      'id', b.id, 'phone', b.phone, 'bill_month', b.bill_month, 'amount', b.amount,
      'due_date', b.due_date, 'paid_at', b.paid_at, 'customers', json_build_object('name', c.name))
      order by b.bill_month desc, b.phone)
    from public.bills b join public.customers c on c.phone = b.phone
    where (p_phone is null or b.phone = p_phone)
      and (p_month is null or b.bill_month = p_month)
      and (not p_unpaid_only or b.paid_at is null)
  ), '[]'::json);
end;
$$;

-- ── ลูกค้า ──
create or replace function public.admin_save_customer(p_code text, p_phone text, p_name text, p_package text, p_monthly_fee numeric, p_is_new boolean)
returns void language plpgsql security definer set search_path = public
as $$
begin
  perform public._require_admin(p_code);
  if p_is_new then
    insert into public.customers (phone, name, package, monthly_fee) values (p_phone, p_name, p_package, p_monthly_fee);
  else
    update public.customers set name = p_name, package = p_package, monthly_fee = p_monthly_fee where phone = p_phone;
  end if;
end;
$$;

create or replace function public.admin_delete_customer(p_code text, p_phone text)
returns void language plpgsql security definer set search_path = public
as $$
begin
  perform public._require_admin(p_code);
  delete from public.customers where phone = p_phone;
end;
$$;

-- ── บิล ──
create or replace function public.admin_save_bill(p_code text, p_id bigint, p_phone text, p_bill_month date, p_amount numeric, p_due_date date)
returns void language plpgsql security definer set search_path = public
as $$
begin
  perform public._require_admin(p_code);
  if p_id is null then
    insert into public.bills (phone, bill_month, amount, due_date) values (p_phone, date_trunc('month', p_bill_month)::date, p_amount, p_due_date);
  else
    update public.bills set bill_month = date_trunc('month', p_bill_month)::date, amount = p_amount, due_date = p_due_date where id = p_id;
  end if;
end;
$$;

create or replace function public.admin_set_paid(p_code text, p_ids bigint[], p_paid boolean)
returns void language plpgsql security definer set search_path = public
as $$
begin
  perform public._require_admin(p_code);
  update public.bills set paid_at = case when p_paid then now() else null end where id = any(p_ids);
end;
$$;

create or replace function public.admin_delete_bill(p_code text, p_id bigint)
returns void language plpgsql security definer set search_path = public
as $$
begin
  perform public._require_admin(p_code);
  delete from public.bills where id = p_id;
end;
$$;

-- ออกบิลเดือนเดียวให้ลูกค้าทุกคน (ข้ามเบอร์ที่มีบิลเดือนนั้นแล้ว)
create or replace function public.admin_create_month_bills(p_code text, p_month date, p_due_day int default 15)
returns int language plpgsql security definer set search_path = public
as $$
declare
  m date := date_trunc('month', p_month)::date;
  n int;
begin
  perform public._require_admin(p_code);
  insert into public.bills (phone, bill_month, amount, due_date)
  select phone, m, monthly_fee, (m + interval '1 month')::date + (least(greatest(p_due_day, 1), 28) - 1)
  from public.customers
  on conflict (phone, bill_month) do nothing;
  get diagnostics n = row_count;
  return n;
end;
$$;

-- ── ข้อมูลตัวอย่าง: ลูกค้า 5 เบอร์ + บิลย้อนหลัง 5 เดือน ──
create or replace function public._seed_demo_data()
returns void
language plpgsql security definer set search_path = public
as $$
declare
  cur date := date_trunc('month', now() at time zone 'Asia/Bangkok')::date;
  m0 date := (cur - interval '5 months')::date;
begin
  delete from public.bills where true;
  delete from public.customers where true;
  insert into public.customers (phone, name, package, monthly_fee) values
   ('0810000001','สมชาย ใจดี','รายเดือน 399',399),
   ('0810000002','สมหญิง รักเรียน','รายเดือน 599',599),
   ('0810000003','มานะ ขยันยิ่ง','รายเดือน 299',299),
   ('0810000004','ปิติ ยินดี','รายเดือน 899',899),
   ('0810000005','ชูใจ สดใส','รายเดือน 399',399);

  insert into public.bills (phone, bill_month, amount, due_date, paid_at)
  select c.phone, m::date,
         c.monthly_fee + case when c.phone = '0810000004' and m = m0 + interval '2 months' then 120 else 0 end,
         (m + interval '1 month')::date + 14,
         case
           when c.phone = '0810000001' then (m + interval '1 month')::date + 5
           when c.phone = '0810000002' and m < m0 + interval '3 months' then (m + interval '1 month')::date + 10
           when c.phone = '0810000003' and m < m0 + interval '1 month' then (m + interval '1 month')::date + 3
           when c.phone = '0810000004' and m <> m0 + interval '2 months' and m < m0 + interval '4 months' then (m + interval '1 month')::date + 7
           when c.phone = '0810000005' and m < m0 + interval '4 months' then (m + interval '1 month')::date + 1
         end
  from public.customers c
  cross join generate_series(m0, (cur - interval '1 month')::date, interval '1 month') m
  where not (c.phone = '0810000001' and m = (cur - interval '1 month')::date);
end;
$$;

create or replace function public.admin_reset_demo(p_code text)
returns void language plpgsql security definer set search_path = public
as $$
begin
  perform public._require_admin(p_code);
  perform public._seed_demo_data();
end;
$$;

-- ── สิทธิ์ ──
revoke all on function public._code_ok(text), public._require_admin(text), public._seed_demo_data() from public, anon, authenticated;
revoke all on function public.admin_status(), public.admin_setup(text), public.admin_login(text), public.admin_change_code(text, text),
  public.admin_customers(text), public.admin_bills(text, text, date, boolean), public.admin_save_customer(text, text, text, text, numeric, boolean),
  public.admin_delete_customer(text, text), public.admin_save_bill(text, bigint, text, date, numeric, date), public.admin_set_paid(text, bigint[], boolean),
  public.admin_delete_bill(text, bigint), public.admin_create_month_bills(text, date, int), public.admin_reset_demo(text) from public;
grant execute on function public.admin_status(), public.admin_setup(text), public.admin_login(text), public.admin_change_code(text, text),
  public.admin_customers(text), public.admin_bills(text, text, date, boolean), public.admin_save_customer(text, text, text, text, numeric, boolean),
  public.admin_delete_customer(text, text), public.admin_save_bill(text, bigint, text, date, numeric, date), public.admin_set_paid(text, bigint[], boolean),
  public.admin_delete_bill(text, bigint), public.admin_create_month_bills(text, date, int), public.admin_reset_demo(text) to anon, authenticated;
grant execute on function public.lookup_bills(text) to anon, authenticated;

-- ใส่ข้อมูลตัวอย่างครั้งแรก
select public._seed_demo_data();
