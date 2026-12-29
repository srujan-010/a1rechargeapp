function maskPhone(value) {
  const digits = String(value || '').replace(/\D/g, '');
  if (digits.length < 4) return '***';
  return `******${digits.slice(-4)}`;
}

function maskToken(value) {
  const str = String(value || '');
  if (str.length <= 6) return '***';
  return `${str.slice(0, 3)}***${str.slice(-3)}`;
}

function sanitizeMessage(msg) {
  return String(msg || '')
    .replace(/(Bearer\s+)[A-Za-z0-9\-._~+/]+=*/gi, '$1[REDACTED]')
    .replace(/(token|password|mpin|otp|secret|apiKey)=([^&\s]+)/gi, '$1=[REDACTED]');
}

const logger = {
  info(tag, message) {
    console.log(`[${tag}] ${sanitizeMessage(message)}`);
  },
  warn(tag, message) {
    console.warn(`[${tag}] WARN: ${sanitizeMessage(message)}`);
  },
  error(tag, message) {
    console.error(`[${tag}] ERROR: ${sanitizeMessage(message)}`);
  },
  maskPhone,
  maskToken,
};

module.exports = logger;
