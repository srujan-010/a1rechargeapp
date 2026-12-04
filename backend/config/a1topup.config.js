require('dotenv').config();

module.exports = {
  baseUrl: process.env.A1TOPUP_BASE_URL || 'https://business.a1topup.com',
  token: process.env.A1TOPUP_API_TOKEN ? String(process.env.A1TOPUP_API_TOKEN).trim() : '',
  format: process.env.A1TOPUP_FORMAT || 'json',
};
