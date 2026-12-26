import { Routes } from '@angular/router';

import { Auth } from './features/auth/auth';
import { Dashboard } from './features/dashboard/dashboard';
import { CreateRoom } from './features/create-room/create-room';
import { JoinRoom } from './features/join-room/join-room';
import { Lobby } from './features/lobby/lobby';

import { authGuard } from './core/guards/auth.guard';
import { guestGuard } from './core/guards/guest.guard';

export const routes: Routes = [
  {
    path: '',
    component: Auth,
    canActivate: [guestGuard]
  },
  {
    path: 'dashboard',
    component: Dashboard,
    canActivate: [authGuard]
  },
  {
    path: 'create-room',
    component: CreateRoom,
    canActivate: [authGuard]
  },
  {
    path: 'join-room',
    component: JoinRoom,
    canActivate: [authGuard]
  },
  {
    path: 'lobby/:code',
    component: Lobby,
    canActivate: [authGuard]
  },
  {
    path: '**',
    redirectTo: ''
  }
];
