import type { NextFunction, Request, RequestHandler, Response } from 'express';
import { ZodError, type ZodTypeAny, type output } from 'zod';
import { AppError } from './errors.js';

export function asyncHandler(
  handler: (req: Request, res: Response, next: NextFunction) => Promise<unknown>,
): RequestHandler {
  return (req, res, next) => {
    handler(req, res, next).catch(next);
  };
}

export function parseBody<S extends ZodTypeAny>(schema: S, req: Request): output<S> {
  try {
    return schema.parse(req.body);
  } catch (error) {
    if (error instanceof ZodError) {
      throw new AppError(
        422,
        'VALIDATION_ERROR',
        'Some fields are invalid',
        error.issues.map((issue) => ({ path: issue.path.join('.'), message: issue.message })),
      );
    }
    throw error;
  }
}

export function parseQuery<S extends ZodTypeAny>(schema: S, req: Request): output<S> {
  try {
    return schema.parse(req.query);
  } catch (error) {
    if (error instanceof ZodError) {
      throw new AppError(
        422,
        'VALIDATION_ERROR',
        'Invalid query parameters',
        error.issues.map((issue) => ({ path: issue.path.join('.'), message: issue.message })),
      );
    }
    throw error;
  }
}
