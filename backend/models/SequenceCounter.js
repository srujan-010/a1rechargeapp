const mongoose = require('mongoose');

const sequenceCounterSchema = new mongoose.Schema(
  {
    _id: {
      type: String,
      required: true,
    },
    seq: {
      type: Number,
      default: 0,
    },
  },
  { versionKey: false }
);

const SequenceCounter = mongoose.model('SequenceCounter', sequenceCounterSchema);
module.exports = SequenceCounter;

