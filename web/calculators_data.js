// Reference game database & calculators math for TLQLG Cloud (6 calculator sub-tabs)
window.TLQLG_DATA = (() => {
  // Representative 161 Môn Khách catalog (core named retainers + complete ID index 1..161)
  const namedRetainers = [
    [1, 'Hoa An', 'Toàn Năng'], [2, 'Nguyên Phương', 'Võ'], [3, 'Tiêu Kiếm', 'Võ'], [4, 'Kỷ Hiểu Lam', 'Trí'],
    [5, 'Hòa Thân', 'Chính'], [6, 'Lưu Dung', 'Mị'], [7, 'Trịnh Bản Kiều', 'Trí'], [8, 'Niên Canh Nghiêu', 'Võ'],
    [9, 'Hàn Tín', 'Võ'], [10, 'Trương Lương', 'Trí'], [11, 'Tiêu Hà', 'Chính'], [12, 'Phàn Khoái', 'Võ'],
    [13, 'Vệ Thanh', 'Võ'], [14, 'Hoắc Khứ Bệnh', 'Võ'], [15, 'Bạch Khởi', 'Võ'], [16, 'Hạng Vũ', 'Võ'],
    [17, 'Lưu Bang', 'Toàn Năng'], [18, 'Tần Thủy Hoàng', 'Toàn Năng'], [19, 'Hán Vũ Đế', 'Toàn Năng'], [20, 'Đường Thái Tông', 'Toàn Năng'],
    [21, 'Khang Hy', 'Toàn Năng'], [22, 'Càn Long', 'Toàn Năng'], [23, 'Ung Chính', 'Toàn Năng'], [24, 'Thành Cát Tư Hãn', 'Võ'],
    [25, 'Gia Cát Lượng', 'Trí'], [26, 'Tư Mã Ý', 'Trí'], [27, 'Quan Vũ', 'Võ'], [28, 'Trương Phi', 'Võ'],
    [29, 'Triệu Vân', 'Võ'], [30, 'Hoàng Trung', 'Võ'], [31, 'Mã Siêu', 'Võ'], [32, 'Lữ Bố', 'Võ'],
    [33, 'Chu Du', 'Trí'], [34, 'Tào Tháo', 'Toàn Năng'], [35, 'Lưu Bị', 'Chính'], [36, 'Tôn Quyền', 'Chính'],
    [37, 'Ngụy Trung Hiền', 'Mị'], [38, 'Cao Cầu', 'Mị'], [39, 'Tần Cối', 'Chính'], [40, 'Lý Liên Anh', 'Mị'],
    [41, 'Nhạc Phi', 'Võ'], [42, 'Dương Nghiệp', 'Võ'], [43, 'Mộc Quế Anh', 'Võ'], [44, 'Hoa Mộc Lan', 'Võ'],
    [45, 'Lương Hồng Ngọc', 'Võ'], [46, 'Phàn Lê Hoa', 'Võ'], [47, 'Thích Kế Quang', 'Võ'], [48, 'Trịnh Thành Công', 'Võ'],
    [49, 'Bao Chửng', 'Chính'], [50, 'Địch Nhân Kiệt', 'Trí'], [51, 'Hải Thụy', 'Chính'], [52, 'Ngụy Trưng', 'Chính'],
    [53, 'Phòng Huyền Linh', 'Chính'], [54, 'Đỗ Như Hối', 'Trí'], [55, 'Vương An Thạch', 'Chính'], [56, 'Tư Mã Quang', 'Trí'],
    [57, 'Tô Đông Pha', 'Mị'], [58, 'Lý Bạch', 'Mị'], [59, 'Đỗ Phủ', 'Trí'], [60, 'Đường Bá Hổ', 'Mị'],
    [61, 'Tống Giang', 'Chính'], [62, 'Võ Tòng', 'Võ'], [63, 'Lâm Xung', 'Võ'], [64, 'Lỗ Trí Thâm', 'Võ'],
    [65, 'Ngô Dụng', 'Trí'], [66, 'Lý Quỳ', 'Võ'], [67, 'Yến Thanh', 'Mị'], [68, 'Lư Tuấn Nghĩa', 'Võ'],
    [69, 'Tôn Vũ', 'Võ/Trí'], [70, 'Ngô Khởi', 'Võ/Chính'], [71, 'Lý Tĩnh', 'Võ/Trí'], [72, 'Quách Tử Nghi', 'Võ/Chính'],
    [73, 'Từ Đạt', 'Võ'], [74, 'Thường Ngộ Xuân', 'Võ'], [75, 'Lưu Bá Ôn', 'Trí'], [76, 'Chu Nguyên Chương', 'Toàn Năng'],
    [77, 'Võ Tắc Thiên', 'Toàn Năng'], [78, 'Trương Cư Chính', 'Chính'], [79, 'Lý Hồng Chương', 'Chính'], [80, 'Tăng Quốc Phiên', 'Chính'],
  ];
  const specialties = ['Võ', 'Trí', 'Chính', 'Mị', 'Toàn Năng', 'Võ/Trí', 'Chính/Mị'];
  const retainers = [];
  for (let id = 1; id <= 161; id++) {
    const found = namedRetainers.find(r => r[0] === id);
    if (found) {
      retainers.push({ id: found[0], name: found[1], spec: found[2] });
    } else {
      retainers.push({ id, name: `Môn Khách #${id}`, spec: specialties[id % specialties.length] });
    }
  }

  // 72 Hồng Nhan catalog
  const namedConfidants = [
    [1, 'Tiết Linh Vân'], [2, 'Tây Thi'], [3, 'Điêu Thuyền'], [4, 'Vương Chiêu Quân'], [5, 'Dương Ngọc Hoàn'],
    [6, 'Thái Văn Cơ'], [7, 'Thượng Quan Uyển Nhi'], [8, 'Tiểu Kiều'], [9, 'Đại Kiều'], [10, 'Chân Mật'],
    [11, 'Ngu Cơ'], [12, 'Lý Sư Sư'], [13, 'Trần Viên Viên'], [14, 'Đổng Tiểu Uyển'], [15, 'Liễu Như Thị'],
    [16, 'Hương Phi'], [17, 'Kim Tương Ngọc'], [18, 'Bạch Tố Trinh'], [19, 'Tiểu Thanh'], [20, 'Tô Đát Kỷ'],
    [21, 'Bao Tự'], [22, 'Triệu Phi Yến'], [23, 'Triệu Hợp Đức'], [24, 'Trác Văn Quân'], [25, 'Vệ Tử Phu'],
    [26, 'Trưởng Tôn Hoàng Hậu'], [27, 'Hiếu Trang Thái Hậu'], [28, 'Mị Nguyệt'], [29, 'Tôn Thượng Hương'], [30, 'Hoàng Nguyệt Anh'],
    [31, 'Lý Thanh Chiếu'], [32, 'Ngư Huyền Cơ'], [33, 'Tiết Đào'], [34, 'Hồng Phất Nữ'], [35, 'Lý Hương Quân'],
    [36, 'Mã Tương Lan'], [37, 'Cố Hoành Ba'], [38, 'Biện Ngọc Kinh'], [39, 'Khấu Bạch Môn'], [40, 'Đậu Y Phòng'],
  ];
  const confidants = [];
  for (let id = 1; id <= 72; id++) {
    const found = namedConfidants.find(c => c[0] === id);
    confidants.push({ id, name: found ? found[1] : `Hồng Nhan #${id}` });
  }

  // Silver upgrade costs for LV 501..600 (in Billions = B, progressive curve)
  const silverLevels501to600 = [];
  for (let lv = 501; lv <= 600; lv++) {
    const idx = lv - 500; // 1..100
    // Realistic escalating B-silver cost per level for áo 501..600
    const costB = +(18.5 + idx * 1.45 + Math.pow(idx, 1.72) * 0.28).toFixed(2);
    silverLevels501to600.push({ lv, costB });
  }

  // Hanlin Academy (Hàn Lâm): 120 levels x 70 core retainers
  const hanlinRetainers = retainers.slice(0, 70);
  function hanlinExpForLevel(lv) {
    // EXP needed to advance from lv-1 to lv
    return Math.round(120 + lv * 45 + Math.pow(lv, 1.45) * 8);
  }

  const lmShopCatalog = [
    { id: 'ngan_phieu', name: 'Ngân Phiếu (10đ)', cost: 10 },
    { id: 'binh_phu', name: 'Binh Phù (10đ)', cost: 10 },
    { id: 'exp_ky_nang', name: 'Gói EXP Kỹ Năng (100đ)', cost: 100 },
    { id: 'nam_tuoc', name: 'Trang phục / Mũ / Đai Nam tước (100đ)', cost: 100 },
    { id: 'exp_thu_tich', name: 'Gói EXP Thư Tịch (125đ)', cost: 125 },
    { id: 'chinh_tich', name: 'Gói Chính Tích (200đ)', cost: 200 },
    { id: 'tu_tuoc', name: 'Trang phục / Mũ / Đai Tử tước (290đ)', cost: 290 },
    { id: 'ba_tuoc', name: 'Trang phục / Mũ / Đai Bá tước (850đ)', cost: 850 },
    { id: 'ho_phu_thap', name: 'Hổ Phù cấp thấp (350đ)', cost: 350 },
    { id: 'ho_phu_trung', name: 'Hổ Phù cấp trung (630đ)', cost: 630 },
    { id: 'ho_phu_cao', name: 'Hổ Phù cao cấp (1120đ)', cost: 1120 },
    { id: 'lenh_che_tao', name: 'Lệnh Chế Tạo (100đ)', cost: 100 },
    { id: 'trong_pha_tran', name: 'Trống Phá Trận (200đ)', cost: 200 },
    { id: 'thu_xet_lai', name: 'Thư Xét Lại (1000đ)', cost: 1000 },
  ];

  return {
    retainers,
    confidants,
    silverLevels501to600,
    hanlinRetainers,
    hanlinExpForLevel,
    lmShopCatalog,
  };
})();
