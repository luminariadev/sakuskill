const express = require('express');
const validateRequest = require('../../middlewares/validate.middleware');
const { authenticate } = require('../../middlewares/auth.middleware');
const {
  rejectClientStatusOverride,
  requireSimulationEnv,
  createPaymentSchema,
  orderIdParamSchema,
  simulateActionSchema,
  walletWithdrawSchema,
  walletTopupSnapSchema,
  walletTopupConfirmSchema,
} = require('./payments.validation');
const paymentsController = require('./payments.controller');

const router = express.Router();

// Webhook publik Midtrans (diverifikasi SHA-512 signature_key)
router.post('/midtrans/webhook', (req, res, next) =>
  paymentsController.midtransWebhook(req, res, next)
);

router.use(authenticate);

// Endpoint Dompet SakuSkill (saldo awal Rp 100.000, riwayat mutasi, tarik, top-up Midtrans)
router.get('/wallet', (req, res, next) => paymentsController.getWalletSummary(req, res, next));
router.post('/wallet/withdraw', validateRequest(walletWithdrawSchema), (req, res, next) =>
  paymentsController.withdrawWallet(req, res, next)
);
router.post('/wallet/topup-midtrans', validateRequest(walletTopupSnapSchema), (req, res, next) =>
  paymentsController.topupMidtransSnap(req, res, next)
);
router.post('/wallet/topup-confirm', validateRequest(walletTopupConfirmSchema), (req, res, next) =>
  paymentsController.confirmTopupMidtrans(req, res, next)
);

router.get('/', (req, res, next) => paymentsController.listMine(req, res, next));

// Kerjaan #1, #4, #5: Buat record payment (status selalu ditetapkan pending oleh backend)
router.post(
  '/',
  rejectClientStatusOverride,
  validateRequest(createPaymentSchema),
  (req, res, next) => paymentsController.initiate(req, res, next)
);

// Alias /checkout agar tetap kompatibel
router.post(
  '/checkout',
  rejectClientStatusOverride,
  validateRequest(createPaymentSchema),
  (req, res, next) => paymentsController.initiate(req, res, next)
);

// Bayar langsung menggunakan Saldo Dompet SakuSkill
router.post(
  '/:orderId/pay-wallet',
  rejectClientStatusOverride,
  validateRequest(orderIdParamSchema),
  (req, res, next) => paymentsController.payWallet(req, res, next)
);

// Buat sesi Midtrans Sandbox Snap & cek status pembayaran Midtrans
router.post(
  '/:orderId/midtrans-snap',
  rejectClientStatusOverride,
  validateRequest(orderIdParamSchema),
  (req, res, next) => paymentsController.createMidtransSnap(req, res, next)
);

router.post(
  '/:orderId/midtrans-check',
  validateRequest(orderIdParamSchema),
  (req, res, next) => paymentsController.checkMidtransStatus(req, res, next)
);

// Kerjaan #2, #3, #4, #5: Action simulasi pending -> success (hanya aktif di demo/development & khusus pelanggan)
router.post(
  '/:orderId/simulate-success',
  requireSimulationEnv,
  rejectClientStatusOverride,
  validateRequest(simulateActionSchema),
  (req, res, next) => paymentsController.simulateSuccess(req, res, next)
);

// Alias /simulate-pay menuju simulateSuccess
router.post(
  '/:orderId/simulate-pay',
  requireSimulationEnv,
  rejectClientStatusOverride,
  validateRequest(simulateActionSchema),
  (req, res, next) => paymentsController.simulateSuccess(req, res, next)
);

// Kerjaan #2, #3, #4, #5, #7: Action simulasi pending -> failed (hanya aktif di demo/development & khusus pelanggan)
router.post(
  '/:orderId/simulate-failed',
  requireSimulationEnv,
  rejectClientStatusOverride,
  validateRequest(simulateActionSchema),
  (req, res, next) => paymentsController.simulateFailed(req, res, next)
);

// Kerjaan #5 & Acceptance Criteria: Tolak tegas jika client mencoba memaksa perubahan status langsung via PATCH/PUT
router.patch('/:orderId/status', (req, res, next) =>
  paymentsController.rejectDirectStatusPatch(req, res, next)
);
router.put('/:orderId/status', (req, res, next) =>
  paymentsController.rejectDirectStatusPatch(req, res, next)
);

router.get('/order/:orderId', validateRequest(orderIdParamSchema), (req, res, next) =>
  paymentsController.getByOrder(req, res, next)
);

router.get('/:orderId', validateRequest(orderIdParamSchema), (req, res, next) =>
  paymentsController.getByOrder(req, res, next)
);

module.exports = router;
