const usersService = require('./users.service');
const { sendSuccess } = require('../../utils/response');

class UsersController {
  async getMe(req, res, next) {
    try {
      const profile = await usersService.getMyProfile(req.user.user_id);
      return sendSuccess(res, {
        statusCode: 200,
        message: 'Data profil berhasil dimuat.',
        data: profile,
      });
    } catch (error) {
      return next(error);
    }
  }

  async updateMe(req, res, next) {
    try {
      const updated = await usersService.updateMyProfile(req.user.user_id, req.validated.body);
      return sendSuccess(res, {
        statusCode: 200,
        message: 'Profil berhasil diperbarui.',
        data: updated,
      });
    } catch (error) {
      return next(error);
    }
  }

  async getPublicProfile(req, res, next) {
    try {
      const profile = await usersService.getPublicProfile(req.validated.params.id);
      return sendSuccess(res, {
        statusCode: 200,
        message: 'Profil publik penyedia jasa berhasil dimuat.',
        data: profile,
      });
    } catch (error) {
      return next(error);
    }
  }

  async getAvatar(req, res, next) {
    try {
      const raw = await usersService.getUserAvatar(req.validated.params.id);
      if (!raw || typeof raw !== 'string') {
        return res.status(404).end();
      }
      const trimmed = raw.trim();
      if (trimmed.startsWith('https://') || trimmed.startsWith('http://')) {
        return res.redirect(302, trimmed);
      }
      const match = /^data:(image\/[a-zA-Z0-9.+-]+);base64,(.+)$/.exec(trimmed);
      if (!match) {
        return res.status(404).end();
      }
      const buffer = Buffer.from(match[2], 'base64');
      res.set('Content-Type', match[1]);
      if (req.query && req.query.v) {
        res.set('Cache-Control', 'public, max-age=31536000, s-maxage=31536000, immutable');
      } else {
        res.set('Cache-Control', 'public, max-age=86400, s-maxage=86400, stale-while-revalidate=604800');
      }
      return res.status(200).send(buffer);
    } catch (error) {
      return next(error);
    }
  }

  async verifyUser(req, res, next) {
    try {
      const result = await usersService.verifyUserAccount(
        req.validated.params.id,
        req.validated.body.status_verifikasi,
        req.user.user_id
      );
      return sendSuccess(res, {
        statusCode: 200,
        message: 'Status verifikasi akun pengguna berhasil diperbarui oleh Administrator.',
        data: result,
      });
    } catch (error) {
      return next(error);
    }
  }
}

module.exports = new UsersController();
