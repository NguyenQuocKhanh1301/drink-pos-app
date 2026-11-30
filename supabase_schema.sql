-- ==========================================================
-- SUPABASE SQL SCHEMA CHO ỨNG DỤNG BÁN NƯỚC (DRINK POS APP)
-- Cấu hình Plan 1 (Immutable Audit Log) + Phân quyền Admin / Nhân viên
-- Chạy script này trong mục SQL Editor của Supabase Project
-- ==========================================================

-- 1. Bảng tài khoản đăng nhập & phân quyền (app_users)
create table if not exists public.app_users (
    id uuid primary key default gen_random_uuid(),
    username text unique not null,
    password_text text not null,
    display_name text not null,
    role text not null check (role in ('admin', 'staff')),
    is_active boolean not null default true,
    created_at timestamptz not null default now()
);

-- Tài khoản Admin mặc định (admin / admin123)
insert into public.app_users (username, password_text, display_name, role)
values ('admin', 'admin123', 'Quản trị viên', 'admin')
on conflict (username) do nothing;

-- 2. Bảng danh mục món nước & thiết lập giá (drinks)
create table if not exists public.drinks (
    id uuid primary key default gen_random_uuid(),
    name text not null,
    base_price integer not null check (base_price >= 0),
    size_l_extra integer not null default 5000 check (size_l_extra >= 0),
    is_active boolean not null default true,
    updated_at timestamptz not null default now()
);

-- 3. Bảng danh mục Topping & giá cộng thêm (toppings)
create table if not exists public.toppings (
    id uuid primary key default gen_random_uuid(),
    name text not null,
    price integer not null default 5000 check (price >= 0),
    is_active boolean not null default true
);

-- 4. Bảng lịch sử bán hàng (sales_records) - Sổ cái bất biến theo Plan 1
-- Không bao giờ xóa hoặc ghi đè bản ghi cũ; sửa đơn tạo bản ghi mới gắn tham chiếu parent_record_id
create table if not exists public.sales_records (
    id uuid primary key default gen_random_uuid(),
    created_at timestamptz not null default now(),
    drink_name text not null,
    size text not null default 'M',
    sugar_level text not null default '100%',
    ice_level text not null default 'Bình thường',
    toppings text[] not null default '{}',
    quantity integer not null default 1 check (quantity > 0),
    total_amount integer not null check (total_amount >= 0),
    customer_name text not null default '',
    payment_method text not null default 'CASH' check (payment_method in ('CASH', 'TRANSFER')),
    status text not null default 'ACTIVE' check (status in ('ACTIVE', 'ADJUSTED', 'VOIDED')),
    created_by text not null default 'admin',
    parent_record_id uuid references public.sales_records(id),
    replaced_by_id uuid references public.sales_records(id),
    adjustment_reason text,
    amount_diff integer not null default 0,
    adjusted_at timestamptz,
    adjusted_by text
);

-- Bổ sung cột nếu bảng sales_records đã tồn tại từ phiên bản trước
alter table public.sales_records add column if not exists customer_name text not null default '';
alter table public.sales_records add column if not exists payment_method text not null default 'CASH';
alter table public.sales_records add column if not exists status text not null default 'ACTIVE';
alter table public.sales_records add column if not exists created_by text not null default 'admin';
alter table public.sales_records add column if not exists parent_record_id uuid references public.sales_records(id);
alter table public.sales_records add column if not exists replaced_by_id uuid references public.sales_records(id);
alter table public.sales_records add column if not exists adjustment_reason text;
alter table public.sales_records add column if not exists amount_diff integer not null default 0;
alter table public.sales_records add column if not exists adjusted_at timestamptz;
alter table public.sales_records add column if not exists adjusted_by text;

-- 5. Bảng nhật ký kiểm toán sửa / huỷ đơn (order_audit_logs)
create table if not exists public.order_audit_logs (
    id uuid primary key default gen_random_uuid(),
    created_at timestamptz not null default now(),
    action_type text not null check (action_type in ('EDIT', 'VOID')),
    original_record_id uuid not null references public.sales_records(id),
    new_record_id uuid references public.sales_records(id),
    old_summary text not null,
    new_summary text not null,
    old_amount integer not null,
    new_amount integer not null,
    amount_diff integer not null,
    reason text not null,
    performed_by text not null
);

-- Bật Row Level Security (RLS)
alter table public.app_users enable row level security;
alter table public.drinks enable row level security;
alter table public.toppings enable row level security;
alter table public.sales_records enable row level security;
alter table public.order_audit_logs enable row level security;

drop policy if exists "Allow all operations on app_users" on public.app_users;
create policy "Allow all operations on app_users" on public.app_users
    for all using (true) with check (true);

drop policy if exists "Allow all operations on drinks" on public.drinks;
create policy "Allow all operations on drinks" on public.drinks
    for all using (true) with check (true);

drop policy if exists "Allow all operations on toppings" on public.toppings;
create policy "Allow all operations on toppings" on public.toppings
    for all using (true) with check (true);

drop policy if exists "Allow all operations on sales_records" on public.sales_records;
create policy "Allow all operations on sales_records" on public.sales_records
    for all using (true) with check (true);

drop policy if exists "Allow all operations on order_audit_logs" on public.order_audit_logs;
create policy "Allow all operations on order_audit_logs" on public.order_audit_logs
    for all using (true) with check (true);

-- ==========================================================
-- 6. VIEWS BÁO CÁO DOANH THU (CHỈ TÍNH ĐƠN ACTIVE) & KIỂM TOÁN
-- ==========================================================

-- Báo cáo theo từng Tuần (bắt đầu từ Thứ Hai)
create or replace view public.weekly_sales_report as
select
    date_trunc('week', created_at at time zone 'Asia/Ho_Chi_Minh')::date as period_start,
    to_char(date_trunc('week', created_at at time zone 'Asia/Ho_Chi_Minh'), 'IYYY-"W"IW') as period_key,
    count(*)::integer as total_orders,
    coalesce(sum(quantity), 0)::integer as total_cups,
    coalesce(sum(total_amount), 0)::integer as total_revenue
from public.sales_records
where status = 'ACTIVE'
group by 1, 2
order by period_start desc;

-- Báo cáo theo từng Tháng
create or replace view public.monthly_sales_report as
select
    date_trunc('month', created_at at time zone 'Asia/Ho_Chi_Minh')::date as period_start,
    to_char(date_trunc('month', created_at at time zone 'Asia/Ho_Chi_Minh'), 'YYYY-MM') as period_key,
    count(*)::integer as total_orders,
    coalesce(sum(quantity), 0)::integer as total_cups,
    coalesce(sum(total_amount), 0)::integer as total_revenue
from public.sales_records
where status = 'ACTIVE'
group by 1, 2
order by period_start desc;

-- Báo cáo theo từng Quý
create or replace view public.quarterly_sales_report as
select
    date_trunc('quarter', created_at at time zone 'Asia/Ho_Chi_Minh')::date as period_start,
    to_char(date_trunc('quarter', created_at at time zone 'Asia/Ho_Chi_Minh'), 'YYYY-"Q"Q') as period_key,
    count(*)::integer as total_orders,
    coalesce(sum(quantity), 0)::integer as total_cups,
    coalesce(sum(total_amount), 0)::integer as total_revenue
from public.sales_records
where status = 'ACTIVE'
group by 1, 2
order by period_start desc;

-- View thống kê các đơn bị sửa / huỷ theo từng nhân viên (Plan 1)
create or replace view public.audit_adjustments_report as
select
    performed_by,
    count(*)::integer as total_actions,
    count(*) filter (where action_type = 'EDIT')::integer as edit_count,
    count(*) filter (where action_type = 'VOID')::integer as void_count,
    coalesce(sum(amount_diff), 0)::integer as net_amount_diff,
    coalesce(sum(case when amount_diff < 0 then amount_diff else 0 end), 0)::integer as total_reduced_amount,
    max(created_at) as last_action_at
from public.order_audit_logs
group by performed_by
order by last_action_at desc;

-- View báo cáo doanh thu theo từng ID / tài khoản nhân viên & phương thức thanh toán
create or replace view public.staff_sales_report as
select
    coalesce(u.id::text, sr.created_by) as staff_id,
    sr.created_by as staff_username,
    coalesce(u.display_name, sr.created_by) as staff_name,
    count(*)::integer as total_orders,
    coalesce(sum(sr.quantity), 0)::integer as total_cups,
    coalesce(sum(sr.total_amount) filter (where sr.payment_method = 'CASH'), 0)::integer as cash_revenue,
    coalesce(sum(sr.total_amount) filter (where sr.payment_method = 'TRANSFER'), 0)::integer as transfer_revenue,
    coalesce(sum(sr.total_amount), 0)::integer as total_revenue
from public.sales_records sr
left join public.app_users u on lower(u.username) = lower(sr.created_by)
where sr.status = 'ACTIVE'
group by 1, 2, 3
order by total_revenue desc;
