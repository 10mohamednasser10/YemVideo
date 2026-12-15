-- YemVideo: tell the database that the push function is the one named swift-endpoint.
-- Run this once in the Supabase SQL Editor.
update public.yv_push_private
  set push_url = 'https://uhmxbvfxowwxpycctpcn.supabase.co/functions/v1/swift-endpoint'
  where id = 1;
