-- ฐานข้อมูลระบบตรวจสอบยอดค่าใช้จ่ายโทรศัพท์ (Supabase / PostgreSQL)
-- รันไฟล์นี้ใน Supabase > SQL Editor ครั้งเดียว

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

-- อีเมลของผู้ดูแลระบบ
create table public.admins (
  email text primary key
);

alter table public.customers enable row level security;
alter table public.bills enable row level security;
alter table public.admins enable row level security;

create or replace function public.is_admin()
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (select 1 from public.admins where email = lower(coalesce(auth.jwt() ->> 'email', '')));
$$;

-- เฉพาะ admin ที่ login แล้วจัดการข้อมูลได้
create policy "admin all customers" on public.customers for all to authenticated using (public.is_admin()) with check (public.is_admin());
create policy "admin all bills" on public.bills for all to authenticated using (public.is_admin()) with check (public.is_admin());
create policy "admin read admins" on public.admins for select to authenticated using (public.is_admin());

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

-- admin: ออกบิลเดือนเดียวให้ลูกค้าทุกคน (ข้ามเบอร์ที่มีบิลเดือนนั้นแล้ว)
create or replace function public.create_month_bills(p_month date, p_due_day int default 15)
returns int
language plpgsql security definer set search_path = public
as $$
declare
  m date := date_trunc('month', p_month)::date;
  n int;
begin
  if not public.is_admin() then
    raise exception 'เฉพาะผู้ดูแลระบบเท่านั้น';
  end if;
  insert into public.bills (phone, bill_month, amount, due_date)
  select phone, m, monthly_fee, (m + interval '1 month')::date + (least(greatest(p_due_day, 1), 28) - 1)
  from public.customers
  on conflict (phone, bill_month) do nothing;
  get diagnostics n = row_count;
  return n;
end;
$$;

revoke all on function public.create_month_bills(date, int) from public, anon;
grant execute on function public.create_month_bills(date, int) to authenticated;
grant execute on function public.lookup_bills(text) to anon, authenticated;
revoke all on function public.is_admin() from public, anon;
grant execute on function public.is_admin() to authenticated;

-- เพิ่มอีเมล admin (แก้เป็นอีเมลของคุณ แล้วสร้างผู้ใช้อีเมลเดียวกันใน Authentication > Users)
-- insert into public.admins (email) values ('your-email@example.com');


-- บัญชีผู้ตรวจงาน (สร้างผู้ใช้อีเมลนี้ใน Authentication > Users ด้วย)
insert into public.admins (email) values ('teacher@phonebill.test') on conflict do nothing;

-- admin: คืนข้อมูลตัวอย่าง (ลบข้อมูลทั้งหมด แล้วใส่ลูกค้า 5 เบอร์และบิลย้อนหลัง 5 เดือน)
create or replace function public.reset_demo_data()
returns void
language plpgsql security definer set search_path = public
as $$
declare
  cur date := date_trunc('month', now() at time zone 'Asia/Bangkok')::date;
  m0 date := (cur - interval '5 months')::date;
begin
  if not public.is_admin() then
    raise exception 'เฉพาะผู้ดูแลระบบเท่านั้น';
  end if;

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

revoke all on function public.reset_demo_data() from public, anon;
grant execute on function public.reset_demo_data() to authenticated;
