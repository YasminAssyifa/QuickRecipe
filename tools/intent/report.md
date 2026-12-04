# Hasil latih model intent

## Data

- Data latih: 1076 kalimat (setelah duplikat dibuang).
- Per sumber: massive 238, synthetic 838.
- Per intent: `cari_resep` 189, `pakai_kulkas` 94, `info_resep` 86, `substitusi_bahan` 93, `daftar_belanja` 78, `rencana_menu` 80, `tips_masak` 41, `bantuan` 96, `di_luar_topik` 319.
- Data uji (ditulis tim, tidak dipakai saat latih): 29 kalimat.

## Model

- Fitur: kata, pasangan kata, dan potongan 3-5 huruf per kata, dibobot TF-IDF.
- Algoritma: Logistic Regression (multinomial, `class_weight=balanced`).
- C terpilih: 3 (dari [1, 3, 10, 30, 100]; C terkecil yang skornya paling jauh 0.01 di bawah skor terbaik).
- Ambang keyakinan: 0.25. Di bawah ambang, aplikasi meminta pengguna memperjelas pertanyaan.
- Jumlah fitur: 7926.

## Validasi silang 5-fold (data latih)

Prediksi di bawah ambang dihitung sebagai `di_luar_topik`.

| Metode | Akurasi | Macro F1 |
|---|---|---|
| Model | 0.866 | 0.855 |
| Baseline kata kunci | 0.721 | 0.684 |

### Model per intent

| Intent | Precision | Recall | F1 | Jumlah |
|---|---|---|---|---|
| `cari_resep` | 0.89 | 0.80 | 0.85 | 189 |
| `pakai_kulkas` | 0.89 | 0.86 | 0.88 | 94 |
| `info_resep` | 0.78 | 0.84 | 0.81 | 86 |
| `substitusi_bahan` | 0.94 | 0.96 | 0.95 | 93 |
| `daftar_belanja` | 0.83 | 0.90 | 0.86 | 78 |
| `rencana_menu` | 0.88 | 0.95 | 0.92 | 80 |
| `tips_masak` | 0.72 | 0.71 | 0.72 | 41 |
| `bantuan` | 0.87 | 0.82 | 0.84 | 96 |
| `di_luar_topik` | 0.87 | 0.89 | 0.88 | 319 |

### Baseline per intent

| Intent | Precision | Recall | F1 | Jumlah |
|---|---|---|---|---|
| `cari_resep` | 0.70 | 0.85 | 0.76 | 189 |
| `pakai_kulkas` | 0.84 | 0.76 | 0.79 | 94 |
| `info_resep` | 0.57 | 0.55 | 0.56 | 86 |
| `substitusi_bahan` | 0.99 | 0.77 | 0.87 | 93 |
| `daftar_belanja` | 0.92 | 0.62 | 0.74 | 78 |
| `rencana_menu` | 0.91 | 0.61 | 0.73 | 80 |
| `tips_masak` | 0.62 | 0.37 | 0.46 | 41 |
| `bantuan` | 0.92 | 0.34 | 0.50 | 96 |
| `di_luar_topik` | 0.64 | 0.88 | 0.74 | 319 |

### Confusion matrix model

| Asli \ Tebakan | cari | kulkas | info | subst | belanja | menu | tips | bantuan | luar |
|---|---|---|---|---|---|---|---|---|---|
| `cari_resep` | 152 | 5 | 3 | 3 | 0 | 10 | 3 | 2 | 11 |
| `pakai_kulkas` | 6 | 81 | 0 | 0 | 5 | 0 | 0 | 1 | 1 |
| `info_resep` | 3 | 0 | 72 | 0 | 4 | 0 | 2 | 0 | 5 |
| `substitusi_bahan` | 0 | 0 | 0 | 89 | 0 | 0 | 1 | 0 | 3 |
| `daftar_belanja` | 2 | 2 | 3 | 0 | 70 | 0 | 0 | 0 | 1 |
| `rencana_menu` | 1 | 2 | 0 | 0 | 0 | 76 | 0 | 1 | 0 |
| `tips_masak` | 0 | 0 | 4 | 2 | 0 | 0 | 29 | 0 | 6 |
| `bantuan` | 0 | 1 | 0 | 0 | 0 | 0 | 0 | 79 | 16 |
| `di_luar_topik` | 6 | 0 | 10 | 1 | 5 | 0 | 5 | 8 | 284 |

Catatan: data latih memuat banyak kalimat yang mirip satu sama lain, jadi angka validasi silang
cenderung lebih tinggi daripada pemakaian nyata. Angka yang jujur adalah hasil data uji di bawah.

## Data uji

| Metode | Akurasi | Macro F1 |
|---|---|---|
| Model | 0.793 | 0.725 |
| Baseline kata kunci | 0.414 | 0.523 |

### Model per intent

| Intent | Precision | Recall | F1 | Jumlah |
|---|---|---|---|---|
| `cari_resep` | 0.71 | 1.00 | 0.83 | 10 |
| `pakai_kulkas` | 0.50 | 1.00 | 0.67 | 1 |
| `rencana_menu` | 1.00 | 0.25 | 0.40 | 8 |
| `bantuan` | 1.00 | 1.00 | 1.00 | 10 |
| `di_luar_topik` | 0.00 | 0.00 | 0.00 | 0 |

### Confusion matrix model

| Asli \ Tebakan | cari | kulkas | info | subst | belanja | menu | tips | bantuan | luar |
|---|---|---|---|---|---|---|---|---|---|
| `cari_resep` | 10 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| `pakai_kulkas` | 0 | 1 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| `info_resep` | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| `substitusi_bahan` | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| `daftar_belanja` | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| `rencana_menu` | 4 | 1 | 0 | 0 | 0 | 2 | 0 | 0 | 1 |
| `tips_masak` | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| `bantuan` | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 10 | 0 |
| `di_luar_topik` | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
