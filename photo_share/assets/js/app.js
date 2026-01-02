// If you want to use Phoenix channels, run `mix help phx.gen.channel`
// to get started and then uncomment the line below.
// import "./user_socket.js"

// You can include dependencies in two ways.
//
// The simplest option is to put them in assets/vendor and
// import them using relative paths:
//
//     import "../vendor/some-package.js"
//
// Alternatively, you can `npm install some-package --prefix assets` and import
// them using a path starting with the package name:
//
//     import "some-package"
//

// Include phoenix_html to handle method=PUT/DELETE in forms and buttons.
import "phoenix_html"
// Establish Phoenix Socket and LiveView configuration.
import {Socket} from "phoenix"
import {LiveSocket} from "phoenix_live_view"
import topbar from "../vendor/topbar"
import * as PushNotifications from "./push-notifications"

let csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content")

// Hooks for LiveView
let Hooks = {}

// Copy to clipboard hook
Hooks.CopyToClipboard = {
  mounted() {
    this.el.addEventListener("click", () => {
      const text = this.el.dataset.clipboardText
      if (navigator.clipboard) {
        navigator.clipboard.writeText(text).then(() => {
          // Show feedback
          const originalTitle = this.el.title
          this.el.title = "Copied!"
          setTimeout(() => {
            this.el.title = originalTitle
          }, 2000)
        })
      } else {
        // Fallback for older browsers
        const textarea = document.createElement('textarea')
        textarea.value = text
        document.body.appendChild(textarea)
        textarea.select()
        document.execCommand('copy')
        document.body.removeChild(textarea)
      }
    })
  }
}

// Store album authentication in localStorage
Hooks.StoreAuth = {
  mounted() {
    this.handleEvent("store_auth", ({slug}) => {
      const authenticated = JSON.parse(localStorage.getItem("authenticated_albums") || "[]")
      if (!authenticated.includes(slug)) {
        authenticated.push(slug)
        localStorage.setItem("authenticated_albums", JSON.stringify(authenticated))
      }
    })
  }
}

// Cache uploader name in localStorage
Hooks.CacheUploaderName = {
  mounted() {
    // Load cached name on mount
    const cachedName = localStorage.getItem("uploader_name")
    if (cachedName) {
      this.pushEvent("load_cached_uploader", { name: cachedName })
    }
    
    // Listen for save event from LiveView
    this.handleEvent("cache_uploader_name", ({ name }) => {
      if (name && name.trim()) {
        localStorage.setItem("uploader_name", name.trim())
      }
    })
  }
}

// Burger menu - close on escape key
Hooks.BurgerMenu = {
  mounted() {
    this.handleEscape = (e) => {
      if (e.key === "Escape") {
        const dropdown = document.getElementById("burger-dropdown")
        const burgerIcon = document.getElementById("burger-icon")
        const closeIcon = document.getElementById("close-icon")
        if (dropdown && !dropdown.classList.contains("hidden")) {
          dropdown.classList.add("hidden")
          burgerIcon.classList.remove("hidden")
          closeIcon.classList.add("hidden")
        }
      }
    }
    document.addEventListener("keydown", this.handleEscape)
  },
  destroyed() {
    document.removeEventListener("keydown", this.handleEscape)
  }
}

// Progressive image loading for lightbox
// Shows blurred thumbnail immediately, then fades in high-quality preview
Hooks.ProgressiveImage = {
  mounted() {
    this.setupProgressiveLoading()
  },
  
  updated() {
    // Re-setup when the image changes (navigating between photos)
    this.setupProgressiveLoading()
  },
  
  setupProgressiveLoading() {
    const placeholder = this.el.querySelector('[data-placeholder="true"]')
    const preview = this.el.querySelector('[data-preview="true"]')
    
    if (!placeholder || !preview) return
    
    // Reset states for new image
    placeholder.style.opacity = '1'
    preview.style.opacity = '0'
    
    // Check if preview is already cached/loaded
    if (preview.complete && preview.naturalWidth > 0) {
      this.showPreview(placeholder, preview)
    } else {
      // Wait for preview to load
      preview.onload = () => this.showPreview(placeholder, preview)
      preview.onerror = () => {
        // On error, just show the placeholder without blur
        placeholder.classList.remove('blur-lg', 'scale-105')
      }
    }
  },
  
  showPreview(placeholder, preview) {
    // Fade in the high-quality preview
    preview.style.opacity = '1'
    
    // After transition, hide the placeholder to save memory
    setTimeout(() => {
      placeholder.style.opacity = '0'
    }, 500)
  }
}

// Fast upload previews using object URLs instead of data URLs
// This avoids reading the entire file into memory for preview generation
Hooks.FastUploadPreview = {
  mounted() {
    this.objectUrls = new Map()
    
    // Watch for file input changes
    this.fileInput = this.el.querySelector('input[type="file"]')
    if (this.fileInput) {
      this.fileInput.addEventListener("change", (e) => this.handleFiles(e.target.files))
    }
    
    // Also handle drag and drop
    this.el.addEventListener("drop", (e) => {
      if (e.dataTransfer && e.dataTransfer.files) {
        // Small delay to let LiveView process the files first
        setTimeout(() => this.handleFiles(e.dataTransfer.files), 100)
      }
    })
  },
  
  handleFiles(files) {
    // Create object URLs for each file and store them
    Array.from(files).forEach((file, index) => {
      if (file.type.startsWith("image/")) {
        const objectUrl = URL.createObjectURL(file)
        this.objectUrls.set(file.name, objectUrl)
        
        // Push event to LiveView with the object URL
        this.pushEvent("fast_preview_ready", {
          name: file.name,
          url: objectUrl
        })
      }
    })
  },
  
  destroyed() {
    // Revoke all object URLs to free memory
    this.objectUrls.forEach((url) => URL.revokeObjectURL(url))
    this.objectUrls.clear()
  }
}

// Push notification subscription hook
Hooks.PushSubscription = {
  mounted() {
    this.albumId = this.el.dataset.albumId
    console.log('[Push] Hook mounted for album:', this.albumId)
    
    // Check if push is supported
    if (!PushNotifications.isSupported()) {
      console.log('[Push] Push notifications not supported on this browser')
      // Show disabled button with tooltip instead of hiding
      this.el.disabled = true
      this.el.classList.add('opacity-30', 'cursor-not-allowed')
      this.el.title = 'Push notifications not supported in this browser'
      return
    }
    
    // Register service worker early
    PushNotifications.registerServiceWorker()
      .then(() => {
        console.log('[Push] Service worker ready')
        // Check initial subscription status after SW is ready
        this.checkSubscriptionStatus()
      })
      .catch(err => {
        console.error('[Push] Service worker registration failed:', err)
        // Show as disabled if SW fails
        this.el.disabled = true
        this.el.classList.add('opacity-30', 'cursor-not-allowed')
        this.el.title = 'Could not initialize notifications'
      })
    
    // Handle toggle click
    this.el.addEventListener("click", () => this.toggleSubscription())
  },
  
  async checkSubscriptionStatus() {
    try {
      const subscribed = await PushNotifications.isSubscribed(this.albumId)
      this.updateUI(subscribed)
      this.pushEvent("push_status_checked", { subscribed })
    } catch (error) {
      console.error('[Push] Status check failed:', error)
    }
  },
  
  async toggleSubscription() {
    const button = this.el
    const wasSubscribed = button.dataset.subscribed === 'true'
    
    // Disable button during operation
    button.disabled = true
    button.classList.add('opacity-50')
    
    try {
      if (wasSubscribed) {
        await PushNotifications.unsubscribe(this.albumId)
        this.updateUI(false)
        this.pushEvent("push_unsubscribed", {})
      } else {
        await PushNotifications.subscribe(this.albumId)
        this.updateUI(true)
        this.pushEvent("push_subscribed", {})
      }
    } catch (error) {
      console.error('[Push] Toggle failed:', error)
      
      // Show error to user
      if (error.message.includes('permission denied')) {
        this.pushEvent("push_error", { error: "Notification permission denied. Please enable notifications in your browser settings." })
      } else {
        this.pushEvent("push_error", { error: error.message })
      }
    } finally {
      button.disabled = false
      button.classList.remove('opacity-50')
    }
  },
  
  updateUI(subscribed) {
    const button = this.el
    const bellIcon = button.querySelector('[data-bell]')
    const checkIcon = button.querySelector('[data-check]')
    
    button.dataset.subscribed = subscribed
    
    if (subscribed) {
      button.classList.add('bg-purple-500/20', 'text-purple-400')
      button.classList.remove('bg-white/10', 'text-white')
      button.title = 'Unsubscribe from notifications'
      if (checkIcon) checkIcon.classList.remove('hidden')
    } else {
      button.classList.remove('bg-purple-500/20', 'text-purple-400')
      button.classList.add('bg-white/10', 'text-white')
      button.title = 'Subscribe to notifications'
      if (checkIcon) checkIcon.classList.add('hidden')
    }
  }
}

let liveSocket = new LiveSocket("/live", Socket, {
  longPollFallbackMs: 2500,
  params: {_csrf_token: csrfToken},
  hooks: Hooks
})

// Show progress bar on live navigation and form submits
topbar.config({barColors: {0: "#29d"}, shadowColor: "rgba(0, 0, 0, .3)"})
window.addEventListener("phx:page-loading-start", _info => topbar.show(300))
window.addEventListener("phx:page-loading-stop", _info => topbar.hide())

// connect if there are any LiveViews on the page
liveSocket.connect()

// expose liveSocket on window for web console debug logs and latency simulation:
// >> liveSocket.enableDebug()
// >> liveSocket.enableLatencySim(1000)  // enabled for duration of browser session
// >> liveSocket.disableLatencySim()
window.liveSocket = liveSocket

