// One-off helper to populate Firestore with demo catalog data.
// Usage: node tool/seed_firestore.js
const PROJECT = 'hrecom-cf66a';
const KEY = 'AIzaSyDLPPM9GN10OhbtWEgXvG530kfd_SLeXPQ';
const BASE = `https://firestore.googleapis.com/v1/projects/${PROJECT}/databases/(default)/documents`;

const img = (id) => `https://picsum.photos/seed/${id}/600/600`;

const categories = [
  { categoryId: 'men', title: 'Men' },
  { categoryId: 'women', title: 'Women' },
  { categoryId: 'shoes', title: 'Shoes' },
  { categoryId: 'bags', title: 'Bags' },
];

const colors = [
  { title: 'Black', rgb: [0, 0, 0] },
  { title: 'White', rgb: [255, 255, 255] },
  { title: 'Blue', rgb: [33, 97, 190] },
];

const products = [
  { productId: 'p1', title: 'Classic T-Shirt', categoryId: 'men', price: 999, discountedPrice: 699, salesNumber: 45, gender: 1 },
  { productId: 'p2', title: 'Denim Jacket', categoryId: 'men', price: 3499, discountedPrice: 0, salesNumber: 25, gender: 1 },
  { productId: 'p3', title: 'Summer Dress', categoryId: 'women', price: 2199, discountedPrice: 1599, salesNumber: 60, gender: 2 },
  { productId: 'p4', title: 'Knit Sweater', categoryId: 'women', price: 2799, discountedPrice: 0, salesNumber: 12, gender: 2 },
  { productId: 'p5', title: 'Running Sneakers', categoryId: 'shoes', price: 4999, discountedPrice: 3299, salesNumber: 80, gender: 1 },
  { productId: 'p6', title: 'Leather Tote', categoryId: 'bags', price: 5499, discountedPrice: 0, salesNumber: 30, gender: 2 },
];

const str = (v) => ({ stringValue: v });
const int = (v) => ({ integerValue: String(v) });
const dbl = (v) => ({ doubleValue: v });
const arr = (values) => ({ arrayValue: { values } });

async function put(path, fields) {
  const res = await fetch(`${BASE}/${path}?key=${KEY}`, {
    method: 'PATCH',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ fields }),
  });
  if (!res.ok) throw new Error(`${path}: ${res.status} ${await res.text()}`);
  console.log('ok', path);
}

(async () => {
  for (const c of categories) {
    await put(`Categories/${c.categoryId}`, {
      categoryId: str(c.categoryId),
      title: str(c.title),
      image: str(img(c.categoryId)),
    });
  }

  for (const p of products) {
    await put(`Products/${p.productId}`, {
      productId: str(p.productId),
      title: str(p.title),
      categoryId: str(p.categoryId),
      price: dbl(p.price),
      discountedPrice: dbl(p.discountedPrice),
      salesNumber: int(p.salesNumber),
      gender: int(p.gender),
      createdDate: { timestampValue: new Date().toISOString() },
      images: arr([img(p.productId + 'a'), img(p.productId + 'b')].map(str)),
      sizes: arr(['S', 'M', 'L', 'XL'].map(str)),
      colors: arr(colors.map((c) => ({
        mapValue: { fields: { title: str(c.title), rgb: arr(c.rgb.map(int)) } },
      }))),
    });
  }
})();
