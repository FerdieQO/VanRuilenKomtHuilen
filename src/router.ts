import { createRouter, createWebHashHistory } from 'vue-router'
import TradesView from './views/TradesView.vue'
import TradeView from './views/TradeView.vue'
import LabelsView from './views/LabelsView.vue'

// Hash-routes (#/...) zodat herladen op GitHub Pages geen 404 geeft.
export const router = createRouter({
  history: createWebHashHistory(),
  routes: [
    { path: '/', name: 'trades', component: TradesView },
    { path: '/voorstel/:id', name: 'trade', component: TradeView, props: (route) => ({ id: Number(route.params.id) }) },
    { path: '/dingen', name: 'labels', component: LabelsView },
    { path: '/:pathMatch(.*)*', redirect: '/' },
  ],
})
