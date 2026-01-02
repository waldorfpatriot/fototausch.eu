/**
 * Push Notifications Module for PhotoShare
 * Handles Web Push subscription and management
 */

const PUSH_CONFIG_URL = '/api/push/config';
const PUSH_SUBSCRIBE_URL = '/api/push/subscribe';
const PUSH_UNSUBSCRIBE_URL = '/api/push/unsubscribe';
const PUSH_STATUS_URL = '/api/push/status';

/**
 * Check if push notifications are supported
 */
export function isSupported() {
  return 'serviceWorker' in navigator && 
         'PushManager' in window && 
         'Notification' in window;
}

/**
 * Check current notification permission status
 */
export function getPermissionStatus() {
  if (!isSupported()) return 'unsupported';
  return Notification.permission; // 'default', 'granted', 'denied'
}

/**
 * Register the service worker
 */
export async function registerServiceWorker() {
  if (!('serviceWorker' in navigator)) {
    throw new Error('Service Worker not supported');
  }

  try {
    const registration = await navigator.serviceWorker.register('/service-worker.js', {
      scope: '/'
    });
    console.log('[Push] Service Worker registered:', registration.scope);
    return registration;
  } catch (error) {
    console.error('[Push] Service Worker registration failed:', error);
    throw error;
  }
}

/**
 * Get the VAPID public key from the server
 */
async function getVapidPublicKey() {
  const response = await fetch(PUSH_CONFIG_URL);
  if (!response.ok) {
    throw new Error('Failed to fetch push configuration');
  }
  const config = await response.json();
  return config.public_key;
}

/**
 * Convert a base64 URL-safe string to Uint8Array for VAPID
 */
function urlBase64ToUint8Array(base64String) {
  const padding = '='.repeat((4 - base64String.length % 4) % 4);
  const base64 = (base64String + padding)
    .replace(/-/g, '+')
    .replace(/_/g, '/');

  const rawData = window.atob(base64);
  const outputArray = new Uint8Array(rawData.length);

  for (let i = 0; i < rawData.length; ++i) {
    outputArray[i] = rawData.charCodeAt(i);
  }
  return outputArray;
}

/**
 * Check if currently subscribed to an album
 */
export async function isSubscribed(albumId) {
  if (!isSupported()) return false;

  try {
    const registration = await navigator.serviceWorker.ready;
    const subscription = await registration.pushManager.getSubscription();
    
    if (!subscription) return false;

    // Check with server
    const response = await fetch(`${PUSH_STATUS_URL}?album_id=${albumId}&endpoint=${encodeURIComponent(subscription.endpoint)}`);
    if (!response.ok) return false;
    
    const data = await response.json();
    return data.subscribed;
  } catch (error) {
    console.error('[Push] Error checking subscription:', error);
    return false;
  }
}

/**
 * Subscribe to push notifications for an album
 */
export async function subscribe(albumId) {
  if (!isSupported()) {
    throw new Error('Push notifications not supported');
  }

  // Request permission if needed
  if (Notification.permission === 'default') {
    const permission = await Notification.requestPermission();
    if (permission !== 'granted') {
      throw new Error('Notification permission denied');
    }
  } else if (Notification.permission === 'denied') {
    throw new Error('Notification permission denied');
  }

  // Register service worker
  const registration = await registerServiceWorker();
  await navigator.serviceWorker.ready;

  // Get VAPID key
  const vapidPublicKey = await getVapidPublicKey();
  const applicationServerKey = urlBase64ToUint8Array(vapidPublicKey);

  // Subscribe to push
  const subscription = await registration.pushManager.subscribe({
    userVisibleOnly: true,
    applicationServerKey
  });

  console.log('[Push] Browser subscription created:', subscription);

  // Send subscription to server
  const subscriptionData = subscription.toJSON();
  const response = await fetch(PUSH_SUBSCRIBE_URL, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      album_id: albumId,
      endpoint: subscriptionData.endpoint,
      keys: subscriptionData.keys
    })
  });

  if (!response.ok) {
    const error = await response.json();
    throw new Error(error.error || 'Subscription failed');
  }

  console.log('[Push] Subscribed to album:', albumId);
  return true;
}

/**
 * Unsubscribe from push notifications for an album
 */
export async function unsubscribe(albumId) {
  if (!isSupported()) return true;

  try {
    const registration = await navigator.serviceWorker.ready;
    const subscription = await registration.pushManager.getSubscription();
    
    if (!subscription) return true;

    // Notify server
    await fetch(PUSH_UNSUBSCRIBE_URL, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        album_id: albumId,
        endpoint: subscription.endpoint
      })
    });

    console.log('[Push] Unsubscribed from album:', albumId);
    return true;
  } catch (error) {
    console.error('[Push] Unsubscribe error:', error);
    throw error;
  }
}

/**
 * Toggle subscription for an album
 */
export async function toggleSubscription(albumId) {
  const subscribed = await isSubscribed(albumId);
  
  if (subscribed) {
    await unsubscribe(albumId);
    return false;
  } else {
    await subscribe(albumId);
    return true;
  }
}

