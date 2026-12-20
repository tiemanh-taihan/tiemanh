# Tiệm in Việt tại Hàn

Web bán hàng cho tiệm in ảnh.

- Trang khách: `index.html` (trang chủ, sản phẩm, giỏ hàng, tra cứu đơn, đánh giá, liên hệ). Link cũ `#khach` vẫn mở trang chủ.
- Trang quản lý: `quan-ly.html` (đăng nhập bằng tài khoản nhân viên): tổng quan, đơn hàng, sản phẩm, kho hàng, khách hàng, đánh giá, trang chủ & tiệm.
- Công cụ ghép ảnh in (bản cũ, giữ nguyên): `thiet-ke.html`, và `in-anh.html`.
- Phần dùng chung: `chung.js`.
- Dữ liệu dùng chung: Supabase. Chạy `supabase/supabase.sql` rồi `supabase/cap-nhat-cua-hang.sql` trong SQL Editor (chạy lại nhiều lần cũng không sao).
- Chạy được khi mạng yếu nhờ `sw.js`; cài như ứng dụng từ Chrome/Edge.
