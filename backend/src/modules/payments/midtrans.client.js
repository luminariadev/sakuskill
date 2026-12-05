const crypto = require('crypto');

/**
 * Klien HTTP ringan untuk Midtrans Sandbox / Production Snap API & Core API Status.
 * Memanfaatkan fetch bawaan Node.js 22 tanpa dependensi tambahan.
 */
class MidtransClient {
  get serverKey() {
    return (process.env.MIDTRANS_SERVER_KEY || '').trim();
  }

  get clientKey() {
    return (process.env.MIDTRANS_CLIENT_KEY || '').trim();
  }

  get merchantId() {
    return (process.env.MIDTRANS_MERCHANT_ID || '').trim();
  }

  get isProduction() {
    return String(process.env.MIDTRANS_IS_PRODUCTION || 'false').toLowerCase() === 'true';
  }

  get snapBaseUrl() {
    return this.isProduction
      ? 'https://app.midtrans.com/snap/v1'
      : 'https://app.sandbox.midtrans.com/snap/v1';
  }

  get apiBaseUrl() {
    return this.isProduction
      ? 'https://api.midtrans.com/v2'
      : 'https://api.sandbox.midtrans.com/v2';
  }

  isConfigured() {
    return this.serverKey.length > 0;
  }

  _authHeader() {
    const encoded = Buffer.from(`${this.serverKey}:`).toString('base64');
    return `Basic ${encoded}`;
  }

  async createSnapTransaction({ orderId, grossAmount, itemTitle, customer }) {
    if (!this.isConfigured()) {
      throw new Error('MIDTRANS_SERVER_KEY belum dikonfigurasi pada server.');
    }

    const amountInt = Math.max(100, Math.round(Number(grossAmount) || 0));
    const safeTitle = String(itemTitle || 'Transaksi SakuSkill').slice(0, 50);

    const payload = {
      transaction_details: {
        order_id: orderId,
        gross_amount: amountInt,
      },
      credit_card: {
        secure: true,
      },
      item_details: [
        {
          id: 'SAKUSKILL-ITEM',
          price: amountInt,
          quantity: 1,
          name: safeTitle,
        },
      ],
      customer_details: customer
        ? {
            first_name: String(customer.nama || 'Mahasiswa').slice(0, 50),
            email: customer.email || undefined,
          }
        : undefined,
    };

    const res = await fetch(`${this.snapBaseUrl}/transactions`, {
      method: 'POST',
      signal: AbortSignal.timeout(12000),
      headers: {
        Accept: 'application/json',
        'Content-Type': 'application/json',
        Authorization: this._authHeader(),
      },
      body: JSON.stringify(payload),
    });

    const data = await res.json().catch(() => ({}));
    if (!res.ok || !data.token) {
      const msg =
        (Array.isArray(data.error_messages) && data.error_messages.join(', ')) ||
        data.status_message ||
        `Midtrans Snap HTTP ${res.status}`;
      throw new Error(msg);
    }

    return {
      token: data.token,
      redirect_url: data.redirect_url,
      client_key: this.clientKey,
      merchant_id: this.merchantId,
      is_sandbox: !this.isProduction,
    };
  }

  async getTransactionStatus(midtransOrderId) {
    if (!this.isConfigured()) {
      throw new Error('MIDTRANS_SERVER_KEY belum dikonfigurasi pada server.');
    }

    const res = await fetch(
      `${this.apiBaseUrl}/${encodeURIComponent(midtransOrderId)}/status`,
      {
        method: 'GET',
        signal: AbortSignal.timeout(10000),
        headers: {
          Accept: 'application/json',
          Authorization: this._authHeader(),
        },
      }
    );

    const data = await res.json().catch(() => ({}));
    return { httpStatus: res.status, data };
  }

  verifySignature({ order_id, status_code, gross_amount, signature_key }) {
    if (!this.serverKey || !order_id || !status_code || !gross_amount || !signature_key) {
      return false;
    }
    const raw = `${order_id}${status_code}${gross_amount}${this.serverKey}`;
    const expected = crypto.createHash('sha512').update(raw).digest('hex');
    return expected.toLowerCase() === String(signature_key).toLowerCase();
  }
}

module.exports = new MidtransClient();
