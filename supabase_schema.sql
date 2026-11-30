-- ==========================================================
-- SUPABASE SQL SCHEMA CHO ỨNG DỤNG BÁN NƯỚC (DRINK POS APP)
-- Chạy script này trong mục SQL Editor của Supabase Project
-- ==========================================================

-- 1. Bảng danh mục món nước & thiết lập giá (drinks)
create table if not exists public.drinks (
    id uuid primary key default gen_random_uuid(),
    name text not null,
    base_price integer not null check (base_price >= 0),
    size_l_extra integer not null default 5000 check (size_l_extra >= 0),
    is_active boolean not null default true,
    updated_at timestamptz not null default now()
);

-- 2. Bảng danh mục Topping & giá cộng thêm (toppings)
create table if not exists public.toppings (
    id uuid primary key default gen_random_uuid(),
    name text not null,
    price integer not null default 5000 check (price >= 0),
    is_active boolean not null default true
);

-- 3. Bảng lịch sử bán hàng (sales_records)
-- Lưu đầy đủ: Ngày giờ (created_at), Tên món (drink_name), Số tiền (total_amount) và các tùy chọn
create table if not exists public.sales_records (
    id uuid primary key default gen_random_uuid(),
    created_at timestamptz not null default now(),
    drink_name text not null,
    size text not null default 'M',
    sugar_level text not null default '100%',
    ice_level text not null default 'Bình thường',
    toppings text[] not null default '{}',
    quantity integer not null default 1 check (quantity > 0),
    total_amount integer not null check (total_amount >= 0)
);

-- Bật Row Level Security (RLS) và cho phép truy cập với Anon Key (cho POS nội bộ)
alter table public.drinks enable row level security;
alter table public.toppings enable row level security;
alter table public.sales_records enable row level security;

create policy "Allow all operations on drinks" on public.drinks
    for all using (true) with check (true);

create policy "Allow all operations on toppings" on public.toppings
    for all using (true) with check (true);

create policy "Allow all operations on sales_records" on public.sales_records
    for all using (true) with check (true);

-- Dữ liệu mẫu ban đầu
insert into public.drinks (name, base_price, size_l_extra) values
    ('Trà sữa truyền thống', 25000, 5000),
    ('Trà đào cam sả', 30000, 5000),
    ('Cà phê sữa đá', 20000, 5000),
    ('Bạc xỉu', 22000, 5000),
    ('Hồng trà kem cheese', 28000, 7000),
    ('Nước ép cam tươi', 30000, 7000);

insert into public.toppings (name, price) values
    ('Trân châu đen', 5000),
    ('Trân châu trắng', 5000),
    ('Thạch dừa', 5000),
    ('Pudding trứng', 7000),
    ('Kem Cheese', 10000);

-- ==========================================================
-- 4. VIEWS BÁO CÁO DOANH THU THEO TUẦN, THÁNG, QUÝ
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
group by 1, 2
order by period_start desc;
