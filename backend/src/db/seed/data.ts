/**
 * Synthetic demo data. All names are generic (no real brands or businesses).
 * Prices are in paise. `image` refers to backend/public/products/<image>.jpg
 * (fetched by scripts/fetch-seed-images.ts; see docs/ATTRIBUTION.md).
 */

export const DEMO_PASSWORD = 'Demo@1234';

export interface SeedUser {
  uid: string;
  email: string;
  name: string;
  phone: string;
  role: 'customer' | 'merchant';
}

export const USERS: SeedUser[] = [
  { uid: 'demo-customer-priya', email: 'priya@localcart.dev', name: 'Priya Sharma', phone: '9876500001', role: 'customer' },
  { uid: 'demo-customer-arjun', email: 'arjun@localcart.dev', name: 'Arjun Rao', phone: '9876500002', role: 'customer' },
  { uid: 'demo-merchant-freshmart', email: 'freshmart@localcart.dev', name: 'Kavya Reddy', phone: '9876500101', role: 'merchant' },
  { uid: 'demo-merchant-dailybake', email: 'dailybake@localcart.dev', name: 'Rohan Iyer', phone: '9876500102', role: 'merchant' },
  { uid: 'demo-merchant-greenbasket', email: 'greenbasket@localcart.dev', name: 'Meera Nair', phone: '9876500103', role: 'merchant' },
];

export const CATEGORIES = [
  { slug: 'fruits-vegetables', name: 'Fruits & Vegetables', icon: 'eco' },
  { slug: 'dairy-eggs', name: 'Dairy & Eggs', icon: 'egg' },
  { slug: 'bakery', name: 'Bakery', icon: 'bakery' },
  { slug: 'staples', name: 'Atta, Rice & Dal', icon: 'grain' },
  { slug: 'snacks', name: 'Snacks', icon: 'cookie' },
  { slug: 'beverages', name: 'Beverages', icon: 'coffee' },
  { slug: 'household', name: 'Household', icon: 'cleaning' },
  { slug: 'personal-care', name: 'Personal Care', icon: 'spa' },
];

export interface SeedMerchant {
  ownerUid: string;
  name: string;
  slug: string;
  description: string;
  phone: string;
  address_line: string;
  city: string;
  pincode: string;
  latitude: number;
  longitude: number;
  delivery_radius_km: number;
  avg_prep_minutes: number;
}

export const MERCHANTS: SeedMerchant[] = [
  {
    ownerUid: 'demo-merchant-freshmart',
    name: 'FreshMart Koramangala',
    slug: 'freshmart-koramangala',
    description: 'Neighbourhood grocery with farm-fresh produce, dairy and daily essentials.',
    phone: '9876500101',
    address_line: '80 Feet Road, 5th Block, Koramangala',
    city: 'Bengaluru',
    pincode: '560095',
    latitude: 12.9352,
    longitude: 77.6245,
    delivery_radius_km: 6,
    avg_prep_minutes: 15,
  },
  {
    ownerUid: 'demo-merchant-dailybake',
    name: 'Daily Bake Indiranagar',
    slug: 'daily-bake-indiranagar',
    description: 'Small-batch breads, cakes and snacks baked fresh every morning.',
    phone: '9876500102',
    address_line: '12th Main, HAL 2nd Stage, Indiranagar',
    city: 'Bengaluru',
    pincode: '560038',
    latitude: 12.9719,
    longitude: 77.6412,
    delivery_radius_km: 5,
    avg_prep_minutes: 20,
  },
  {
    ownerUid: 'demo-merchant-greenbasket',
    name: 'Green Basket Organics',
    slug: 'green-basket-hsr',
    description: 'Certified organic staples, cold-pressed oils and seasonal produce.',
    phone: '9876500103',
    address_line: '27th Main, Sector 2, HSR Layout',
    city: 'Bengaluru',
    pincode: '560102',
    latitude: 12.9116,
    longitude: 77.6474,
    delivery_radius_km: 7,
    avg_prep_minutes: 25,
  },
];

export interface SeedProduct {
  merchant: string; // merchant slug
  category: string; // category slug
  name: string;
  description: string;
  unit: string;
  price: number; // paise
  mrp: number; // paise
  stock: number;
  featured?: boolean;
  image: string;
  maxPerOrder?: number;
  lowStockThreshold?: number;
}

const F = 'freshmart-koramangala';
const B = 'daily-bake-indiranagar';
const G = 'green-basket-hsr';

export const PRODUCTS: SeedProduct[] = [
  // ---- FreshMart: produce, dairy, staples, household ----
  { merchant: F, category: 'fruits-vegetables', name: 'Robusta Bananas', description: 'Naturally ripened, sweet and creamy. Great for breakfast and smoothies.', unit: '1 dozen', price: 6900, mrp: 8000, stock: 40, featured: true, image: 'bananas' },
  { merchant: F, category: 'fruits-vegetables', name: 'Hybrid Tomatoes', description: 'Firm, juicy tomatoes for curries, salads and chutneys.', unit: '1 kg', price: 3900, mrp: 4800, stock: 60, image: 'tomatoes' },
  { merchant: F, category: 'fruits-vegetables', name: 'Red Onions', description: 'Pungent Nashik-style red onions, the base of every Indian kitchen.', unit: '1 kg', price: 4500, mrp: 5500, stock: 80, image: 'onions' },
  { merchant: F, category: 'fruits-vegetables', name: 'Potatoes', description: 'All-purpose potatoes for fries, sabzi and parathas.', unit: '1 kg', price: 3500, mrp: 4000, stock: 70, image: 'potatoes' },
  { merchant: F, category: 'fruits-vegetables', name: 'Shimla Apples', description: 'Crisp, sweet-tart apples from Himachal orchards.', unit: '4 pcs (approx. 600 g)', price: 16900, mrp: 19900, stock: 25, featured: true, image: 'apples' },
  { merchant: F, category: 'fruits-vegetables', name: 'Fresh Coriander', description: 'Aromatic coriander bunch for garnishing.', unit: '1 bunch', price: 1500, mrp: 2000, stock: 3, image: 'coriander', lowStockThreshold: 5 },
  { merchant: F, category: 'fruits-vegetables', name: 'Carrots', description: 'Sweet, crunchy carrots for halwa, salads and juices.', unit: '500 g', price: 3200, mrp: 3800, stock: 35, image: 'carrots' },
  { merchant: F, category: 'fruits-vegetables', name: 'Lemons', description: 'Juicy lemons packed with vitamin C.', unit: '250 g', price: 2500, mrp: 3000, stock: 0, image: 'lemons' },
  { merchant: F, category: 'dairy-eggs', name: 'Toned Milk', description: 'Pasteurised toned milk, 3% fat. Delivered chilled.', unit: '500 ml', price: 2900, mrp: 2900, stock: 50, featured: true, image: 'milk', maxPerOrder: 6 },
  { merchant: F, category: 'dairy-eggs', name: 'Farm Fresh Eggs', description: 'Brown eggs from free-range hens.', unit: '6 pcs', price: 6000, mrp: 7200, stock: 30, image: 'eggs' },
  { merchant: F, category: 'dairy-eggs', name: 'Malai Paneer', description: 'Soft, fresh cottage cheese made daily.', unit: '200 g', price: 9000, mrp: 10000, stock: 4, image: 'paneer', lowStockThreshold: 6 },
  { merchant: F, category: 'dairy-eggs', name: 'Thick Curd', description: 'Set curd made from whole milk.', unit: '400 g', price: 4500, mrp: 5000, stock: 20, image: 'curd' },
  { merchant: F, category: 'staples', name: 'Sona Masoori Rice', description: 'Lightweight, aromatic everyday rice.', unit: '5 kg', price: 39900, mrp: 47500, stock: 15, image: 'rice' },
  { merchant: F, category: 'staples', name: 'Toor Dal', description: 'Unpolished split pigeon peas for sambar and dal.', unit: '1 kg', price: 16500, mrp: 19000, stock: 22, image: 'toor-dal' },
  { merchant: F, category: 'household', name: 'Lemon Dishwash Liquid', description: 'Cuts grease fast, gentle on hands.', unit: '500 ml', price: 11000, mrp: 12500, stock: 18, image: 'dishwash' },
  { merchant: F, category: 'beverages', name: 'Tender Coconut', description: 'Naturally sweet tender coconut, freshly cut on order.', unit: '1 pc', price: 5500, mrp: 6000, stock: 12, image: 'coconut' },
  { merchant: F, category: 'personal-care', name: 'Neem & Tulsi Soap', description: 'Herbal bathing bar with neem and tulsi extracts.', unit: '4 x 75 g', price: 14000, mrp: 16000, stock: 25, image: 'soap' },

  // ---- Daily Bake: bakery, snacks, beverages ----
  { merchant: B, category: 'bakery', name: 'Classic Sourdough Loaf', description: '36-hour fermented sourdough with a crackly crust.', unit: '450 g', price: 22000, mrp: 22000, stock: 8, featured: true, image: 'sourdough', maxPerOrder: 3 },
  { merchant: B, category: 'bakery', name: 'Whole Wheat Bread', description: '100% whole wheat sandwich loaf, no maida.', unit: '400 g', price: 6500, mrp: 7000, stock: 20, image: 'wheat-bread' },
  { merchant: B, category: 'bakery', name: 'Butter Croissant', description: 'Flaky, all-butter croissant laminated in-house.', unit: '2 pcs', price: 15000, mrp: 16000, stock: 14, featured: true, image: 'croissant' },
  { merchant: B, category: 'bakery', name: 'Chocolate Chip Cookies', description: 'Chewy cookies loaded with dark chocolate chips.', unit: '6 pcs', price: 18000, mrp: 20000, stock: 16, image: 'cookies' },
  { merchant: B, category: 'bakery', name: 'Banana Walnut Cake', description: 'Moist tea-time loaf cake with toasted walnuts.', unit: '350 g', price: 26000, mrp: 28000, stock: 6, image: 'banana-cake' },
  { merchant: B, category: 'bakery', name: 'Garlic Focaccia', description: 'Olive oil focaccia with roasted garlic and rosemary.', unit: '1 slab', price: 19000, mrp: 19000, stock: 2, image: 'focaccia', lowStockThreshold: 4 },
  { merchant: B, category: 'bakery', name: 'Pav Buns', description: 'Soft, fluffy pav for vada pav and pav bhaji.', unit: '6 pcs', price: 4000, mrp: 4500, stock: 30, image: 'pav' },
  { merchant: B, category: 'snacks', name: 'Masala Khari', description: 'Crisp puff pastry sticks with a hint of spice.', unit: '200 g', price: 9000, mrp: 10000, stock: 22, image: 'khari' },
  { merchant: B, category: 'snacks', name: 'Banana Chips', description: 'Kerala-style chips fried in coconut oil.', unit: '200 g', price: 11000, mrp: 12000, stock: 18, image: 'banana-chips' },
  { merchant: B, category: 'beverages', name: 'Filter Coffee Powder', description: 'South Indian coffee-chicory blend, 80:20.', unit: '250 g', price: 21000, mrp: 24000, stock: 12, featured: true, image: 'coffee' },
  { merchant: B, category: 'beverages', name: 'Masala Chai Blend', description: 'Assam tea with cardamom, ginger and cinnamon.', unit: '250 g', price: 17500, mrp: 19500, stock: 15, image: 'tea' },

  // ---- Green Basket: organic produce, staples, oils ----
  { merchant: G, category: 'fruits-vegetables', name: 'Organic Spinach', description: 'Pesticide-free palak, washed and bundled.', unit: '250 g', price: 3500, mrp: 4000, stock: 20, image: 'spinach' },
  { merchant: G, category: 'fruits-vegetables', name: 'Organic Cucumbers', description: 'Cool, crunchy cucumbers for salads and raita.', unit: '500 g', price: 4200, mrp: 5000, stock: 25, image: 'cucumbers' },
  { merchant: G, category: 'fruits-vegetables', name: 'Pomegranate', description: 'Ruby-red arils, sweet with a mild tang.', unit: '2 pcs (approx. 500 g)', price: 14900, mrp: 17900, stock: 18, featured: true, image: 'pomegranate' },
  { merchant: G, category: 'fruits-vegetables', name: 'Organic Ginger', description: 'Fresh, fibrous ginger root for chai and curries.', unit: '200 g', price: 3800, mrp: 4500, stock: 30, image: 'ginger' },
  { merchant: G, category: 'fruits-vegetables', name: 'Green Capsicum', description: 'Glossy bell peppers for stir-fries.', unit: '500 g', price: 4800, mrp: 6000, stock: 22, image: 'capsicum' },
  { merchant: G, category: 'staples', name: 'Stone-ground Whole Wheat Atta', description: 'Chakki-ground from organic sharbati wheat.', unit: '5 kg', price: 34900, mrp: 39900, stock: 14, featured: true, image: 'atta' },
  { merchant: G, category: 'staples', name: 'Organic Moong Dal', description: 'Split yellow moong, easy to digest.', unit: '1 kg', price: 18900, mrp: 21000, stock: 16, image: 'moong-dal' },
  { merchant: G, category: 'staples', name: 'Brown Rice', description: 'Unpolished brown rice, rich in fibre.', unit: '1 kg', price: 14500, mrp: 16000, stock: 12, image: 'brown-rice' },
  { merchant: G, category: 'staples', name: 'Cold-pressed Groundnut Oil', description: 'Wood-pressed (ghani) groundnut oil.', unit: '1 L', price: 38000, mrp: 42000, stock: 10, image: 'groundnut-oil' },
  { merchant: G, category: 'staples', name: 'Raw Forest Honey', description: 'Unprocessed multi-floral honey.', unit: '500 g', price: 32000, mrp: 36000, stock: 9, image: 'honey' },
  { merchant: G, category: 'snacks', name: 'Roasted Makhana', description: 'Lightly salted roasted fox nuts.', unit: '100 g', price: 15000, mrp: 17500, stock: 20, image: 'makhana' },
  { merchant: G, category: 'snacks', name: 'Mixed Dry Fruits', description: 'Almonds, cashews, raisins and walnuts.', unit: '250 g', price: 29900, mrp: 34900, stock: 11, image: 'dry-fruits' },
  { merchant: G, category: 'dairy-eggs', name: 'A2 Desi Cow Ghee', description: 'Bilona-churned ghee from grass-fed cows.', unit: '500 ml', price: 79900, mrp: 89900, stock: 5, image: 'ghee', lowStockThreshold: 5 },
  { merchant: G, category: 'household', name: 'Plant-based Floor Cleaner', description: 'Biodegradable cleaner with citrus oils.', unit: '1 L', price: 19900, mrp: 24900, stock: 13, image: 'floor-cleaner' },
  { merchant: G, category: 'personal-care', name: 'Herbal Shampoo', description: 'Sulphate-free shampoo with hibiscus and amla.', unit: '200 ml', price: 24900, mrp: 29900, stock: 10, image: 'shampoo' },
];

export const DEMO_ADDRESSES = [
  {
    uid: 'demo-customer-priya',
    label: 'Home',
    recipient_name: 'Priya Sharma',
    phone: '9876500001',
    line1: 'Flat 304, Lake View Apartments, 6th Cross',
    line2: '4th Block, Koramangala',
    landmark: 'Near Forum Mall',
    city: 'Bengaluru',
    pincode: '560034',
    latitude: 12.9339,
    longitude: 77.6301,
    is_default: true,
  },
  {
    uid: 'demo-customer-priya',
    label: 'Work',
    recipient_name: 'Priya Sharma',
    phone: '9876500001',
    line1: 'Tower B, Embassy TechVillage',
    line2: 'Outer Ring Road, Devarabisanahalli',
    landmark: null,
    city: 'Bengaluru',
    pincode: '560103',
    latitude: 12.9293,
    longitude: 77.6863,
    is_default: false,
  },
  {
    uid: 'demo-customer-arjun',
    label: 'Home',
    recipient_name: 'Arjun Rao',
    phone: '9876500002',
    line1: '221, 17th Main Road',
    line2: 'HSR Layout Sector 3',
    landmark: 'Opposite BDA Complex',
    city: 'Bengaluru',
    pincode: '560102',
    latitude: 12.9121,
    longitude: 77.6446,
    is_default: true,
  },
];
