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

// Theme update hook - updates data-theme attribute on html element
Hooks.ThemeUpdate = {
  mounted() {
    // Check localStorage first, then data attribute, then default to creme
    const storedTheme = localStorage.getItem('theme')
    const initialTheme = storedTheme || this.el.dataset.theme || 'creme'
    document.documentElement.setAttribute('data-theme', initialTheme)

    // Listen for theme_changed event from LiveView
    this.handleEvent("theme_changed", ({theme}) => {
      document.documentElement.setAttribute('data-theme', theme)
      localStorage.setItem('theme', theme)
    })
  },
  
  updated() {
    // Update theme when LiveView updates
    const theme = this.el.dataset.theme || 'creme'
    document.documentElement.setAttribute('data-theme', theme)
  }
}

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

// Theme color picker hook - allows live editing of CSS variables
Hooks.ThemeColorPicker = {
  mounted() {
    // Default theme colors for reset functionality
    this.defaultColors = {
      creme: {
        '--bg-primary': '#FFF8F0',
        '--bg-secondary': '#F5EDE0',
        '--bg-tertiary': '#F0E6D6',
        '--text-primary': '#1F2937',
        '--text-secondary': '#4B5563',
        '--text-muted': '#6B7280',
        '--accent-primary': '#DC2626',
        '--accent-secondary': '#B91C1C',
        '--border-color': 'rgba(31, 41, 55, 0.1)',
        '--shadow-color': 'rgba(0, 0, 0, 0.1)',
        '--scrollbar-track': 'rgba(0, 0, 0, 0.05)',
        '--scrollbar-thumb': 'rgba(0, 0, 0, 0.2)'
      },
      dark: {
        '--bg-primary': '#0f172a',
        '--bg-secondary': '#1e293b',
        '--bg-tertiary': '#334155',
        '--text-primary': '#ffffff',
        '--text-secondary': '#cbd5e1',
        '--text-muted': '#94a3b8',
        '--accent-primary': '#a855f7',
        '--accent-secondary': '#ec4899',
        '--border-color': 'rgba(255, 255, 255, 0.1)',
        '--shadow-color': 'rgba(0, 0, 0, 0.3)',
        '--scrollbar-track': 'rgba(255, 255, 255, 0.05)',
        '--scrollbar-thumb': 'rgba(255, 255, 255, 0.2)'
      }
    }
    
    // Load saved custom colors from localStorage
    this.loadCustomColors()
    
    // Setup color pickers
    this.setupColorPickers()
    
    // Setup reset button
    this.setupResetButton()
    
    // Listen for theme changes to reload colors
    this.themeObserver = new MutationObserver(() => {
      this.loadCustomColors()
      this.setupColorPickers()
    })
    
    this.themeObserver.observe(document.documentElement, {
      attributes: true,
      attributeFilter: ['data-theme']
    })
  },
  
  destroyed() {
    if (this.themeObserver) {
      this.themeObserver.disconnect()
    }
  },
  
  loadCustomColors() {
    const saved = localStorage.getItem('customThemeColors')
    if (saved) {
      try {
        const customColors = JSON.parse(saved)
        const currentTheme = document.documentElement.getAttribute('data-theme') || 'creme'
        const themeColors = customColors[currentTheme] || {}
        
        // Apply saved colors
        Object.entries(themeColors).forEach(([varName, value]) => {
          document.documentElement.style.setProperty(varName, value)
        })
      } catch (e) {
        console.error('Failed to load custom colors:', e)
      }
    }
  },
  
  saveCustomColors() {
    const currentTheme = document.documentElement.getAttribute('data-theme') || 'creme'
    const customColors = JSON.parse(localStorage.getItem('customThemeColors') || '{}')
    
    // Get all current CSS variable values
    const computed = getComputedStyle(document.documentElement)
    const themeColors = {}
    
    Object.keys(this.defaultColors[currentTheme]).forEach(varName => {
      const value = computed.getPropertyValue(varName).trim()
      // Only save if different from default
      if (value && value !== this.defaultColors[currentTheme][varName]) {
        themeColors[varName] = value
      }
    })
    
    customColors[currentTheme] = themeColors
    localStorage.setItem('customThemeColors', JSON.stringify(customColors))
  },
  
  setupColorPickers() {
    // Find all color picker buttons
    const colorButtons = this.el.querySelectorAll('[data-color-picker]')
    
    colorButtons.forEach(button => {
      const varName = button.dataset.colorVar
      const colorInput = button.querySelector('input[type="color"]')
      
      if (!colorInput) return
      
      // Get current color value
      const currentColor = getComputedStyle(document.documentElement)
        .getPropertyValue(varName).trim()
      
      // Convert rgba/rgb to hex if needed
      const hexColor = this.colorToHex(currentColor)
      if (hexColor) {
        colorInput.value = hexColor
      }
      
      // Handle color input change
      colorInput.addEventListener('input', (e) => {
        const newColor = e.target.value
        const varName = e.target.dataset.colorVar
        
        // For rgba colors (border-color, shadow-color, scrollbar), preserve opacity
        if (varName.includes('border') || varName.includes('shadow') || varName.includes('scrollbar')) {
          // Extract alpha from original color if it exists
          const originalColor = getComputedStyle(document.documentElement)
            .getPropertyValue(varName).trim()
          const alphaMatch = originalColor.match(/rgba?\([^)]+,\s*([\d.]+)\)/)
          const alpha = alphaMatch ? alphaMatch[1] : '0.1'
          
          // Convert hex to rgba
          const r = parseInt(newColor.slice(1, 3), 16)
          const g = parseInt(newColor.slice(3, 5), 16)
          const b = parseInt(newColor.slice(5, 7), 16)
          const rgbaColor = `rgba(${r}, ${g}, ${b}, ${alpha})`
          
          document.documentElement.style.setProperty(varName, rgbaColor)
        } else {
          // For solid colors, use hex directly
          document.documentElement.style.setProperty(varName, newColor)
        }
        
        this.saveCustomColors()
        this.showSaveConfirmation()
        
        // Update button preview
        const preview = button.querySelector('[data-color-preview]')
        if (preview) {
          if (varName.includes('text')) {
            // For text colors, update the text color
            preview.style.color = newColor
          } else if (varName.includes('border') || varName.includes('shadow') || varName.includes('scrollbar')) {
            // For rgba colors, show the solid color in preview
            preview.style.backgroundColor = newColor
          } else {
            // For background/accent colors
            preview.style.backgroundColor = newColor
          }
        }
      })
      
      // Handle button click to open color picker
      button.addEventListener('click', (e) => {
        // Don't trigger if clicking directly on the input
        if (e.target !== colorInput) {
          colorInput.click()
        }
      })
    })
  },
  
  setupResetButton() {
    const resetButton = this.el.querySelector('[data-reset-theme-colors]')
    if (!resetButton) return
    
    resetButton.addEventListener('click', () => {
      const currentTheme = document.documentElement.getAttribute('data-theme') || 'creme'
      const defaultColors = this.defaultColors[currentTheme]
      
      // Reset all colors to default
      Object.entries(defaultColors).forEach(([varName, value]) => {
        document.documentElement.style.setProperty(varName, value)
      })
      
      // Clear saved custom colors for current theme
      const customColors = JSON.parse(localStorage.getItem('customThemeColors') || '{}')
      delete customColors[currentTheme]
      localStorage.setItem('customThemeColors', JSON.stringify(customColors))
      
      // Update all color inputs
      const colorInputs = this.el.querySelectorAll('input[type="color"]')
      colorInputs.forEach(input => {
        const varName = input.dataset.colorVar
        const defaultColor = this.colorToHex(defaultColors[varName])
        if (defaultColor) {
          input.value = defaultColor
        }
      })
      
      // Update all previews
      const previews = this.el.querySelectorAll('[data-color-preview]')
      previews.forEach(preview => {
        const varName = preview.dataset.colorVar
        const defaultColor = defaultColors[varName]
        
        if (varName.includes('text')) {
          // For text colors, update the text color
          preview.style.color = this.colorToHex(defaultColor) || defaultColor
        } else {
          // For other colors, update background
          const hexColor = this.colorToHex(defaultColor)
          preview.style.backgroundColor = hexColor || defaultColor
        }
      })
    })
  },
  
  showSaveConfirmation() {
    // Remove existing confirmation if any
    const existing = this.el.querySelector('.save-confirmation')
    if (existing) {
      existing.remove()
    }
    
    // Create confirmation message
    const confirmation = document.createElement('div')
    confirmation.className = 'save-confirmation fixed top-4 right-4 bg-green-500/90 text-white px-4 py-2 rounded-lg shadow-lg z-50 flex items-center gap-2 animate-fade-in'
    confirmation.innerHTML = `
      <svg xmlns="http://www.w3.org/2000/svg" class="w-5 h-5" fill="none" viewBox="0 0 24 24" stroke="currentColor" stroke-width="2">
        <path stroke-linecap="round" stroke-linejoin="round" d="M9 12.75L11.25 15 15 9.75M21 12a9 9 0 11-18 0 9 9 0 0118 0z" />
      </svg>
      <span>Gespeichert</span>
    `
    
    document.body.appendChild(confirmation)
    
    // Remove after 2 seconds
    setTimeout(() => {
      confirmation.style.opacity = '0'
      confirmation.style.transition = 'opacity 0.3s ease-out'
      setTimeout(() => confirmation.remove(), 300)
    }, 2000)
  },
  
  colorToHex(color) {
    if (!color) return null
    
    // If already hex, return it
    if (color.startsWith('#')) {
      return color
    }
    
    // Handle rgba/rgb
    const rgbaMatch = color.match(/rgba?\((\d+),\s*(\d+),\s*(\d+)(?:,\s*[\d.]+)?\)/)
    if (rgbaMatch) {
      const r = parseInt(rgbaMatch[1]).toString(16).padStart(2, '0')
      const g = parseInt(rgbaMatch[2]).toString(16).padStart(2, '0')
      const b = parseInt(rgbaMatch[3]).toString(16).padStart(2, '0')
      return `#${r}${g}${b}`
    }
    
    return null
  },
  
  updated() {
    // Re-setup when LiveView updates (e.g., theme change)
    this.setupColorPickers()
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

