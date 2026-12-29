const mongoose = require('mongoose');
const logger = require('../utils/logger');

const connectDB = async () => {
  try {
    if (!process.env.MONGODB_URI) {
      logger.error('Database', 'MONGODB_URI is not configured.');
      process.exit(1);
    }

    await mongoose.connect(process.env.MONGODB_URI, {
      maxPoolSize: 20,
      minPoolSize: 5,
      serverSelectionTimeoutMS: 5000,
      socketTimeoutMS: 30000,
    });
    logger.info('Database', 'Connected successfully');
  } catch (error) {
    logger.error('Database', error.message);
    process.exit(1);
  }
};

module.exports = connectDB;
