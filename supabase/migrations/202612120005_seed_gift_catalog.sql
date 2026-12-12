-- Starter LUMORA gift catalogue. Replace or enrich asset_url with owned artwork before launch.
insert into public.gifts(name,asset_url,coin_price,is_active)
select seed.name,null,seed.coin_price,true
from (values
  ('وردة لومورا',10::bigint),
  ('قلب مضيء',25::bigint),
  ('نجمة ذهبية',50::bigint),
  ('تاج ملكي',100::bigint),
  ('صندوق مفاجآت',150::bigint),
  ('سيارة فاخرة',500::bigint),
  ('يخت الأحلام',1000::bigint),
  ('قلعة لومورا',2500::bigint)
) as seed(name,coin_price)
where not exists(select 1 from public.gifts g where g.name=seed.name);
