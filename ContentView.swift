import SwiftUI
import SwiftData
import PhotosUI
import Combine
import UserNotifications
import AVFoundation

// MARK: - Data Models
@Model
final class User {
    var id: UUID
    var name: String
    var email: String
    var password: String
    var createdAt: Date
    var totalScans: Int
    var recycledItems: Int
    var averageScore: Double
    
    init(name: String, email: String, password: String) {
        self.id = UUID()
        self.name = name
        self.email = email
        self.password = password
        self.createdAt = Date()
        self.totalScans = 0
        self.recycledItems = 0
        self.averageScore = 0.0
    }
}

@Model
final class ScanHistory {
    var id: UUID
    var itemName: String
    var category: String
    var sustainabilityScore: Int
    var recommendation: String
    var timestamp: Date
    var imageData: Data?
    
    init(itemName: String, category: String, sustainabilityScore: Int, recommendation: String, imageData: Data? = nil) {
        self.id = UUID()
        self.itemName = itemName
        self.category = category
        self.sustainabilityScore = sustainabilityScore
        self.recommendation = recommendation
        self.timestamp = Date()
        self.imageData = imageData
    }
}

// MARK: - View Models
class AuthViewModel: ObservableObject {
    @Published var isAuthenticated = false
    @Published var currentUser: User?
    @Published var isGuest = false
    @Published var errorMessage = ""
    
    private var modelContext: ModelContext?
    
    func setModelContext(_ context: ModelContext) {
        self.modelContext = context
    }
    
    func login(email: String, password: String) -> Bool {
        guard let context = modelContext else { return false }
        
        let descriptor = FetchDescriptor<User>(
            predicate: #Predicate { user in
                user.email == email && user.password == password
            }
        )
        
        do {
            let users = try context.fetch(descriptor)
            if let user = users.first {
                currentUser = user
                isAuthenticated = true
                isGuest = false
                return true
            } else {
                errorMessage = "Invalid email or password"
                return false
            }
        } catch {
            errorMessage = "Login failed: \(error.localizedDescription)"
            return false
        }
    }
    
    func register(name: String, email: String, password: String) -> Bool {
        guard let context = modelContext else { return false }
        
        // Check if email already exists
        let descriptor = FetchDescriptor<User>(
            predicate: #Predicate { user in
                user.email == email
            }
        )
        
        do {
            let existingUsers = try context.fetch(descriptor)
            if !existingUsers.isEmpty {
                errorMessage = "Email already registered"
                return false
            }
            
            let newUser = User(name: name, email: email, password: password)
            context.insert(newUser)
            try context.save()
            
            currentUser = newUser
            isAuthenticated = true
            isGuest = false
            return true
        } catch {
            errorMessage = "Registration failed: \(error.localizedDescription)"
            return false
        }
    }
    
    func continueAsGuest() {
        isGuest = true
        isAuthenticated = true
        currentUser = nil
    }
    
    func logout() {
        isAuthenticated = false
        isGuest = false
        currentUser = nil
    }
}

class ScanViewModel: ObservableObject {
    @Published var lastResult: AnalysisResult? = nil
    @Published var isAnimatingScore = false
    @Published var scanHistory: [ScanHistory] = []
    
    func addScan(_ result: AnalysisResult, imageData: Data?, context: ModelContext, user: User?) {
        let scan = ScanHistory(
            itemName: result.itemName,
            category: result.category,
            sustainabilityScore: result.sustainabilityScore,
            recommendation: result.recommendation,
            imageData: imageData
        )
        context.insert(scan)
        
        // Update user statistics
        if let user = user {
            user.totalScans += 1
            user.recycledItems += 1
            user.averageScore = ((user.averageScore * Double(user.totalScans - 1)) + Double(result.sustainabilityScore)) / Double(user.totalScans)
        }
        
        try? context.save()
    }
    
    func loadHistory(context: ModelContext) {
        let descriptor = FetchDescriptor<ScanHistory>(sortBy: [SortDescriptor(\.timestamp, order: .reverse)])
        do {
            scanHistory = try context.fetch(descriptor)
        } catch {
            print("Failed to load history: \(error)")
        }
    }
}

class NotificationManager: ObservableObject {
    @Published var notifications: [AppNotification] = []
    @Published var unreadCount: Int = 0
    
    init() {
        requestPermission()
        loadNotifications()
    }
    
    func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { granted, error in
            if granted {
                print("Notification permission granted")
            }
        }
    }
    
    func loadNotifications() {
        notifications = [
            AppNotification(
                title: "🎉 Welcome to GreenLens!",
                message: "Start scanning items to track your environmental impact and make sustainable choices.",
                type: .achievement,
                timestamp: Date().addingTimeInterval(-300),
                isRead: false
            ),
            AppNotification(
                title: "🌱 Great Progress!",
                message: "You've scanned 10 items this week. Keep up the eco-friendly habits!",
                type: .achievement,
                timestamp: Date().addingTimeInterval(-3600),
                isRead: false
            ),
            AppNotification(
                title: "✨ New Feature Available",
                message: "Try our new Carbon Footprint tracker in the Profile section.",
                type: .update,
                timestamp: Date().addingTimeInterval(-7200),
                isRead: true
            ),
            AppNotification(
                title: "📊 Weekly Sustainability Report",
                message: "Your impact this week: 5.2kg CO₂ saved, 42L water conserved!",
                type: .report,
                timestamp: Date().addingTimeInterval(-86400),
                isRead: false
            ),
            AppNotification(
                title: "🎯 Achievement Unlocked",
                message: "Eco Warrior! You've maintained a 90+ sustainability score for 7 days.",
                type: .achievement,
                timestamp: Date().addingTimeInterval(-172800),
                isRead: true
            )
        ]
        updateUnreadCount()
    }
    
    func addNotification(title: String, message: String, type: NotificationType) {
        let notification = AppNotification(title: title, message: message, type: type, timestamp: Date(), isRead: false)
        notifications.insert(notification, at: 0)
        updateUnreadCount()
        
        // Send local notification
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = message
        content.sound = .default
        
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: trigger)
        
        UNUserNotificationCenter.current().add(request)
    }
    
    func markAsRead(_ notification: AppNotification) {
        if let index = notifications.firstIndex(where: { $0.id == notification.id }) {
            notifications[index].isRead = true
            updateUnreadCount()
        }
    }
    
    func markAllAsRead() {
        for index in notifications.indices {
            notifications[index].isRead = true
        }
        updateUnreadCount()
    }
    
    func deleteNotification(_ notification: AppNotification) {
        notifications.removeAll { $0.id == notification.id }
        updateUnreadCount()
    }
    
    private func updateUnreadCount() {
        unreadCount = notifications.filter { !$0.isRead }.count
    }
}

class SettingsManager: ObservableObject {
    @AppStorage("notificationsEnabled") var notificationsEnabled = true {
        didSet {
            if notificationsEnabled {
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { _, _ in }
            }
        }
    }
    @AppStorage("darkModeEnabled") var darkModeEnabled = true
    @AppStorage("hapticFeedback") var hapticFeedback = true
    @AppStorage("autoSave") var autoSave = true
    @AppStorage("shareAnalytics") var shareAnalytics = false
    @AppStorage("languageCode") var languageCode = "en"
    @AppStorage("cameraQuality") var cameraQuality = "high"
    @AppStorage("soundEnabled") var soundEnabled = true
    @AppStorage("biometricEnabled") var biometricEnabled = false
    
    let appVersion = "2.0.0"
    let buildNumber = "2024.02"
    
    func resetToDefaults() {
        notificationsEnabled = true
        darkModeEnabled = true
        hapticFeedback = true
        autoSave = true
        shareAnalytics = false
        languageCode = "en"
        cameraQuality = "high"
        soundEnabled = true
        biometricEnabled = false
    }
}
// MARK: - Supporting Models
struct ActionButton: View {
    let icon: String
    let title: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))

                Text(title)
                    .font(.system(size: 16, weight: .bold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [.accentGreen, .accentBlue],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .shadow(color: Color.accentGreen.opacity(0.35),
                            radius: 12, x: 0, y: 6)
            }
        }
        .buttonStyle(SpringButtonStyle())
    }
}

// MARK: - Main App
struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @StateObject private var authViewModel = AuthViewModel()
    @StateObject private var scanModel = ScanViewModel()
    @StateObject private var notificationManager = NotificationManager()
    @StateObject private var settingsManager = SettingsManager()
    @State private var selectedTab = 0
    @State private var showOnboarding = true
    @Namespace private var animation

    var body: some View {
        Group {
            if showOnboarding {
                OnboardingView(showOnboarding: $showOnboarding)
            } else if !authViewModel.isAuthenticated {
                AuthenticationView()
                    .environmentObject(authViewModel)
            } else {
                MainAppView(
                    scanModel: scanModel,
                    notificationManager: notificationManager,
                    settingsManager: settingsManager,
                    selectedTab: $selectedTab,
                    animation: animation
                )
                .environmentObject(authViewModel)
            }
        }
        .preferredColorScheme(settingsManager.darkModeEnabled ? .dark : .light)
        .onAppear {
            authViewModel.setModelContext(modelContext)
            scanModel.loadHistory(context: modelContext)
        }
    }
}

// MARK: - Authentication View
struct AuthenticationView: View {
    @EnvironmentObject private var authViewModel: AuthViewModel
    @State private var showLogin = true
    @State private var animateIn = false
    
    var body: some View {
        ZStack {
            AnimatedBackground()
                .ignoresSafeArea()
            
            VStack(spacing: 0) {
                if showLogin {
                    LoginView(showLogin: $showLogin)
                        .transition(.asymmetric(
                            insertion: .move(edge: .leading),
                            removal: .move(edge: .trailing)
                        ))
                } else {
                    RegisterView(showLogin: $showLogin)
                        .transition(.asymmetric(
                            insertion: .move(edge: .trailing),
                            removal: .move(edge: .leading)
                        ))
                }
            }
        }
    }
}

// MARK: - Login View
struct LoginView: View {
    @EnvironmentObject private var authViewModel: AuthViewModel
    @Binding var showLogin: Bool
    @State private var email = ""
    @State private var password = ""
    @State private var showPassword = false
    @State private var animateIn = false
    @State private var isLoading = false
    @FocusState private var focusedField: LoginField?
    
    enum LoginField {
        case email, password
    }
    
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 32) {
                Spacer(minLength: 60)
                
                // Logo and Title
                VStack(spacing: 20) {
                    ZStack {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [.accentGreen, .accentBlue],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 120, height: 120)
                            .shadow(color: Color.accentGreen.opacity(0.5), radius: 30, x: 0, y: 15)
                            .scaleEffect(animateIn ? 1 : 0.5)
                        
                        Image(systemName: "leaf.fill")
                            .font(.system(size: 56, weight: .bold))
                            .foregroundStyle(.white)
                            .rotationEffect(.degrees(animateIn ? 0 : -180))
                    }
                    
                    VStack(spacing: 8) {
                        Text("Welcome Back")
                            .font(.system(size: 36, weight: .bold))
                            .foregroundStyle(.white)
                        
                        Text("Login to continue your sustainability journey")
                            .font(.system(size: 16))
                            .foregroundStyle(.white.opacity(0.8))
                            .multilineTextAlignment(.center)
                    }
                }
                .opacity(animateIn ? 1 : 0)
                .offset(y: animateIn ? 0 : 20)
                
                // Login Form
                VStack(spacing: 20) {
                    // Email Field
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Email")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.8))
                        
                        HStack(spacing: 12) {
                            Image(systemName: "envelope.fill")
                                .font(.system(size: 18))
                                .foregroundStyle(.accentGreen)
                                .frame(width: 24)
                            
                            TextField("Enter your email", text: $email)
                                .textContentType(.emailAddress)
                                .keyboardType(.emailAddress)
                                .autocapitalization(.none)
                                .foregroundStyle(.white)
                                .focused($focusedField, equals: .email)
                                .submitLabel(.next)
                                .onSubmit {
                                    focusedField = .password
                                }
                        }
                        .padding(18)
                        .background {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(.ultraThinMaterial)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(
                                            focusedField == .email ? Color.accentGreen : Color.white.opacity(0.2),
                                            lineWidth: focusedField == .email ? 2 : 1
                                        )
                                }
                        }
                    }
                    
                    // Password Field
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Password")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.8))
                        
                        HStack(spacing: 12) {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 18))
                                .foregroundStyle(.accentGreen)
                                .frame(width: 24)
                            
                            Group {
                                if showPassword {
                                    TextField("Enter your password", text: $password)
                                } else {
                                    SecureField("Enter your password", text: $password)
                                }
                            }
                            .textContentType(.password)
                            .foregroundStyle(.white)
                            .focused($focusedField, equals: .password)
                            .submitLabel(.go)
                            .onSubmit {
                                handleLogin()
                            }
                            
                            Button {
                                showPassword.toggle()
                            } label: {
                                Image(systemName: showPassword ? "eye.slash.fill" : "eye.fill")
                                    .font(.system(size: 16))
                                    .foregroundStyle(.white.opacity(0.6))
                            }
                        }
                        .padding(18)
                        .background {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(.ultraThinMaterial)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(
                                            focusedField == .password ? Color.accentGreen : Color.white.opacity(0.2),
                                            lineWidth: focusedField == .password ? 2 : 1
                                        )
                                }
                        }
                    }
                    
                    // Error Message
                    if !authViewModel.errorMessage.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 14))
                            Text(authViewModel.errorMessage)
                                .font(.system(size: 14))
                        }
                        .foregroundStyle(.red)
                        .padding(.horizontal, 4)
                        .transition(.scale.combined(with: .opacity))
                    }
                    
                    // Login Button
                    Button {
                        handleLogin()
                    } label: {
                        ZStack {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [.accentGreen, .accentBlue],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .shadow(color: Color.accentGreen.opacity(0.5), radius: 20, x: 0, y: 10)
                            
                            if isLoading {
                                ProgressView()
                                    .tint(.white)
                                    .scaleEffect(1.2)
                            } else {
                                HStack(spacing: 12) {
                                    Image(systemName: "arrow.right.circle.fill")
                                        .font(.system(size: 20, weight: .semibold))
                                    Text("Login")
                                        .font(.system(size: 18, weight: .bold))
                                }
                                .foregroundStyle(.white)
                            }
                        }
                        .frame(height: 60)
                    }
                    .buttonStyle(SpringButtonStyle())
                    .disabled(email.isEmpty || password.isEmpty || isLoading)
                    .opacity((email.isEmpty || password.isEmpty || isLoading) ? 0.6 : 1.0)
                    
                    // Divider
                    HStack(spacing: 12) {
                        Rectangle()
                            .fill(.white.opacity(0.3))
                            .frame(height: 1)
                        
                        Text("or")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white.opacity(0.6))
                        
                        Rectangle()
                            .fill(.white.opacity(0.3))
                            .frame(height: 1)
                    }
                    .padding(.vertical, 8)
                    
                    // Continue as Guest
                    Button {
                        authViewModel.continueAsGuest()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "person.fill.questionmark")
                                .font(.system(size: 18, weight: .semibold))
                            Text("Continue as Guest")
                                .font(.system(size: 16, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(.white.opacity(0.15))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(.white.opacity(0.3), lineWidth: 1)
                                }
                        }
                    }
                    .buttonStyle(SpringButtonStyle())
                    
                    // Register Link
                    HStack(spacing: 6) {
                        Text("Don't have an account?")
                            .font(.system(size: 15))
                            .foregroundStyle(.white.opacity(0.7))
                        
                        Button {
                            withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) {
                                authViewModel.errorMessage = ""
                                showLogin = false
                            }
                        } label: {
                            Text("Register here")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.accentGreen)
                        }
                    }
                    .padding(.top, 8)
                }
                .padding(.horizontal, 24)
                .opacity(animateIn ? 1 : 0)
                .offset(y: animateIn ? 0 : 30)
                
                Spacer(minLength: 40)
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.8, dampingFraction: 0.7).delay(0.2)) {
                animateIn = true
            }
        }
    }
    
    private func handleLogin() {
        focusedField = nil
        authViewModel.errorMessage = ""
        isLoading = true
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            let success = authViewModel.login(email: email, password: password)
            isLoading = false
            
            if success {
                let haptics = UINotificationFeedbackGenerator()
                haptics.notificationOccurred(.success)
            } else {
                let haptics = UINotificationFeedbackGenerator()
                haptics.notificationOccurred(.error)
            }
        }
    }
}

// MARK: - Register View
struct RegisterView: View {
    @EnvironmentObject private var authViewModel: AuthViewModel
    @Binding var showLogin: Bool
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var showPassword = false
    @State private var showConfirmPassword = false
    @State private var animateIn = false
    @State private var isLoading = false
    @FocusState private var focusedField: RegisterField?
    
    enum RegisterField {
        case name, email, password, confirmPassword
    }
    
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 32) {
                Spacer(minLength: 40)
                
                // Logo and Title
                VStack(spacing: 20) {
                    ZStack {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [.accentGreen, .accentBlue],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 100, height: 100)
                            .shadow(color: Color.accentGreen.opacity(0.5), radius: 30, x: 0, y: 15)
                            .scaleEffect(animateIn ? 1 : 0.5)
                        
                        Image(systemName: "person.badge.plus.fill")
                            .font(.system(size: 48, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    
                    VStack(spacing: 8) {
                        Text("Create Account")
                            .font(.system(size: 32, weight: .bold))
                            .foregroundStyle(.white)
                        
                        Text("Join the sustainability movement today")
                            .font(.system(size: 15))
                            .foregroundStyle(.white.opacity(0.8))
                            .multilineTextAlignment(.center)
                    }
                }
                .opacity(animateIn ? 1 : 0)
                .offset(y: animateIn ? 0 : 20)
                
                // Register Form
                VStack(spacing: 18) {
                    // Name Field
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Full Name")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.8))
                        
                        HStack(spacing: 12) {
                            Image(systemName: "person.fill")
                                .font(.system(size: 18))
                                .foregroundStyle(.accentGreen)
                                .frame(width: 24)
                            
                            TextField("Enter your full name", text: $name)
                                .textContentType(.name)
                                .foregroundStyle(.white)
                                .focused($focusedField, equals: .name)
                                .submitLabel(.next)
                                .onSubmit { focusedField = .email }
                        }
                        .padding(18)
                        .background {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(.ultraThinMaterial)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(
                                            focusedField == .name ? Color.accentGreen : Color.white.opacity(0.2),
                                            lineWidth: focusedField == .name ? 2 : 1
                                        )
                                }
                        }
                    }
                    
                    // Email Field
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Email")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.8))
                        
                        HStack(spacing: 12) {
                            Image(systemName: "envelope.fill")
                                .font(.system(size: 18))
                                .foregroundStyle(.accentGreen)
                                .frame(width: 24)
                            
                            TextField("Enter your email", text: $email)
                                .textContentType(.emailAddress)
                                .keyboardType(.emailAddress)
                                .autocapitalization(.none)
                                .foregroundStyle(.white)
                                .focused($focusedField, equals: .email)
                                .submitLabel(.next)
                                .onSubmit { focusedField = .password }
                        }
                        .padding(18)
                        .background {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(.ultraThinMaterial)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(
                                            focusedField == .email ? Color.accentGreen : Color.white.opacity(0.2),
                                            lineWidth: focusedField == .email ? 2 : 1
                                        )
                                }
                        }
                    }
                    
                    // Password Field
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Password")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.8))
                        
                        HStack(spacing: 12) {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 18))
                                .foregroundStyle(.accentGreen)
                                .frame(width: 24)
                            
                            Group {
                                if showPassword {
                                    TextField("Create a password", text: $password)
                                } else {
                                    SecureField("Create a password", text: $password)
                                }
                            }
                            .textContentType(.newPassword)
                            .foregroundStyle(.white)
                            .focused($focusedField, equals: .password)
                            .submitLabel(.next)
                            .onSubmit { focusedField = .confirmPassword }
                            
                            Button {
                                showPassword.toggle()
                            } label: {
                                Image(systemName: showPassword ? "eye.slash.fill" : "eye.fill")
                                    .font(.system(size: 16))
                                    .foregroundStyle(.white.opacity(0.6))
                            }
                        }
                        .padding(18)
                        .background {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(.ultraThinMaterial)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(
                                            focusedField == .password ? Color.accentGreen : Color.white.opacity(0.2),
                                            lineWidth: focusedField == .password ? 2 : 1
                                        )
                                }
                        }
                    }
                    
                    // Confirm Password Field
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Confirm Password")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.8))
                        
                        HStack(spacing: 12) {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 18))
                                .foregroundStyle(.accentGreen)
                                .frame(width: 24)
                            
                            Group {
                                if showConfirmPassword {
                                    TextField("Confirm your password", text: $confirmPassword)
                                } else {
                                    SecureField("Confirm your password", text: $confirmPassword)
                                }
                            }
                            .textContentType(.newPassword)
                            .foregroundStyle(.white)
                            .focused($focusedField, equals: .confirmPassword)
                            .submitLabel(.go)
                            .onSubmit { handleRegister() }
                            
                            Button {
                                showConfirmPassword.toggle()
                            } label: {
                                Image(systemName: showConfirmPassword ? "eye.slash.fill" : "eye.fill")
                                    .font(.system(size: 16))
                                    .foregroundStyle(.white.opacity(0.6))
                            }
                        }
                        .padding(18)
                        .background {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(.ultraThinMaterial)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(
                                            focusedField == .confirmPassword ? Color.accentGreen : Color.white.opacity(0.2),
                                            lineWidth: focusedField == .confirmPassword ? 2 : 1
                                        )
                                }
                        }
                    }
                    
                    // Password validation indicator
                    if !password.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            PasswordValidationRow(isValid: password.count >= 8, text: "At least 8 characters")
                            PasswordValidationRow(isValid: password == confirmPassword && !confirmPassword.isEmpty, text: "Passwords match")
                        }
                        .padding(.horizontal, 4)
                        .transition(.scale.combined(with: .opacity))
                    }
                    
                    // Error Message
                    if !authViewModel.errorMessage.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 14))
                            Text(authViewModel.errorMessage)
                                .font(.system(size: 14))
                        }
                        .foregroundStyle(.red)
                        .padding(.horizontal, 4)
                        .transition(.scale.combined(with: .opacity))
                    }
                    
                    // Register Button
                    Button {
                        handleRegister()
                    } label: {
                        ZStack {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [.accentGreen, .accentBlue],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .shadow(color: Color.accentGreen.opacity(0.5), radius: 20, x: 0, y: 10)
                            
                            if isLoading {
                                ProgressView()
                                    .tint(.white)
                                    .scaleEffect(1.2)
                            } else {
                                HStack(spacing: 12) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 20, weight: .semibold))
                                    Text("Create Account")
                                        .font(.system(size: 18, weight: .bold))
                                }
                                .foregroundStyle(.white)
                            }
                        }
                        .frame(height: 60)
                    }
                    .buttonStyle(SpringButtonStyle())
                    .disabled(!isFormValid || isLoading)
                    .opacity((!isFormValid || isLoading) ? 0.6 : 1.0)
                    .padding(.top, 8)
                    
                    // Login Link
                    HStack(spacing: 6) {
                        Text("Already have an account?")
                            .font(.system(size: 15))
                            .foregroundStyle(.white.opacity(0.7))
                        
                        Button {
                            withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) {
                                authViewModel.errorMessage = ""
                                showLogin = true
                            }
                        } label: {
                            Text("Login here")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.accentGreen)
                        }
                    }
                    .padding(.top, 8)
                }
                .padding(.horizontal, 24)
                .opacity(animateIn ? 1 : 0)
                .offset(y: animateIn ? 0 : 30)
                
                Spacer(minLength: 40)
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.8, dampingFraction: 0.7).delay(0.2)) {
                animateIn = true
            }
        }
    }
    
    private var isFormValid: Bool {
        !name.isEmpty &&
        !email.isEmpty &&
        email.contains("@") &&
        password.count >= 8 &&
        password == confirmPassword
    }
    
    private func handleRegister() {
        focusedField = nil
        authViewModel.errorMessage = ""
        
        guard password == confirmPassword else {
            authViewModel.errorMessage = "Passwords do not match"
            return
        }
        
        guard password.count >= 8 else {
            authViewModel.errorMessage = "Password must be at least 8 characters"
            return
        }
        
        isLoading = true
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            let success = authViewModel.register(name: name, email: email, password: password)
            isLoading = false
            
            if success {
                let haptics = UINotificationFeedbackGenerator()
                haptics.notificationOccurred(.success)
            } else {
                let haptics = UINotificationFeedbackGenerator()
                haptics.notificationOccurred(.error)
            }
        }
    }
}

struct PasswordValidationRow: View {
    let isValid: Bool
    let text: String
    
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: isValid ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 14))
                .foregroundStyle(isValid ? .green : .white.opacity(0.4))
            
            Text(text)
                .font(.system(size: 13))
                .foregroundStyle(isValid ? .white : .white.opacity(0.6))
        }
    }
}

// MARK: - Main App View
struct MainAppView: View {
    @EnvironmentObject private var authViewModel: AuthViewModel
    @ObservedObject var scanModel: ScanViewModel
    @ObservedObject var notificationManager: NotificationManager
    @ObservedObject var settingsManager: SettingsManager
    @Binding var selectedTab: Int
    var animation: Namespace.ID
    
    var body: some View {
        ZStack {
            AnimatedBackground()
                .ignoresSafeArea()
            
            VStack(spacing: 0) {
                TabView(selection: $selectedTab) {
                    ScanView()
                        .environmentObject(scanModel)
                        .environmentObject(settingsManager)
                        .environmentObject(authViewModel)
                        .environmentObject(notificationManager)
                        .tag(0)
                    
                    ResultView()
                        .environmentObject(scanModel)
                        .tag(1)
                    
                    HistoryView()
                        .environmentObject(scanModel)
                        .tag(2)
                    
                    ProfileView()
                        .environmentObject(notificationManager)
                        .environmentObject(settingsManager)
                        .environmentObject(authViewModel)
                        .tag(3)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                
                CustomTabBar(
                    selectedTab: $selectedTab,
                    unreadCount: notificationManager.unreadCount,
                    namespace: animation
                )
                .padding(.horizontal)
                .padding(.bottom, 8)
            }
        }
        .tint(Color.accentGreen)
    }
}

// MARK: - Onboarding Flow
struct OnboardingView: View {
    @Binding var showOnboarding: Bool
    @State private var currentPage = 0
    
    var body: some View {
        ZStack {
            AnimatedBackground()
                .ignoresSafeArea()
            
            VStack(spacing: 0) {
                TabView(selection: $currentPage) {
                    MissionSlide()
                        .tag(0)
                    
                    ImpactSlide()
                        .tag(1)
                    
                    FutureVisionSlide()
                        .tag(2)
                }
                .tabViewStyle(.page)
                .indexViewStyle(.page(backgroundDisplayMode: .always))
                
                Button {
                    withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) {
                        if currentPage < 2 {
                            currentPage += 1
                        } else {
                            showOnboarding = false
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Text(currentPage < 2 ? "Next" : "Get Started")
                            .font(.system(size: 18, weight: .bold))
                        Image(systemName: currentPage < 2 ? "arrow.right" : "arrow.right.circle.fill")
                            .font(.system(size: 16, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [.accentGreen, .accentBlue],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .shadow(color: Color.accentGreen.opacity(0.4), radius: 16, x: 0, y: 8)
                    }
                }
                .buttonStyle(SpringButtonStyle())
                .padding(.horizontal, 24)
                .padding(.bottom, 40)
                
                if currentPage < 2 {
                    Button {
                        showOnboarding = false
                    } label: {
                        Text("Skip")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    .padding(.bottom, 20)
                }
            }
        }
    }
}

// MARK: - Mission Slide
struct MissionSlide: View {
    @State private var appear = false
    
    var body: some View {
        VStack(spacing: 32) {
            Spacer()
            
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [.accentGreen.opacity(0.3), .accentBlue.opacity(0.3)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 200, height: 200)
                    .blur(radius: 40)
                    .scaleEffect(appear ? 1.2 : 0.8)
                    .opacity(appear ? 0.6 : 0)
                
                Image(systemName: "leaf.circle.fill")
                    .font(.system(size: 120))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.accentGreen, .accentBlue],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .shadow(color: Color.accentGreen.opacity(0.5), radius: 30, x: 0, y: 15)
                    .scaleEffect(appear ? 1 : 0.5)
                    .rotationEffect(.degrees(appear ? 0 : -180))
            }
            .frame(height: 220)
            
            VStack(spacing: 16) {
                Text("Our Mission")
                    .font(.system(size: 36, weight: .bold))
                    .foregroundStyle(.white)
                    .opacity(appear ? 1 : 0)
                    .offset(y: appear ? 0 : 20)
                
                Text("Empowering users to make eco-friendly decisions through AI-powered guidance on sustainable disposal and reuse of everyday items")
                    .font(.system(size: 18))
                    .foregroundStyle(.white.opacity(0.9))
                    .multilineTextAlignment(.center)
                    .lineSpacing(6)
                    .padding(.horizontal, 32)
                    .opacity(appear ? 1 : 0)
                    .offset(y: appear ? 0 : 20)
            }
            
            Spacer()
        }
        .onAppear {
            withAnimation(.spring(response: 0.8, dampingFraction: 0.7)) {
                appear = true
            }
        }
    }
}

// MARK: - Impact Slide
struct ImpactSlide: View {
    @State private var appear = false
    
    let impacts = [
        ("checkmark.seal.fill", "Correct Waste Segregation", "Learn the right way to dispose"),
        ("bolt.circle.fill", "Real-time Guidance", "Instant sustainability tips"),
        ("globe.americas.fill", "Reduce Pollution", "Make a positive environmental impact")
    ]
    
    var body: some View {
        VStack(spacing: 32) {
            Spacer()
            
            VStack(spacing: 20) {
                Text("Our Impact")
                    .font(.system(size: 36, weight: .bold))
                    .foregroundStyle(.white)
                    .opacity(appear ? 1 : 0)
                    .offset(y: appear ? 0 : -20)
                
                Text("Making a difference, one scan at a time")
                    .font(.system(size: 16))
                    .foregroundStyle(.white.opacity(0.8))
                    .opacity(appear ? 1 : 0)
            }
            
            VStack(spacing: 20) {
                ForEach(Array(impacts.enumerated()), id: \.offset) { index, impact in
                    ImpactCard(
                        icon: impact.0,
                        title: impact.1,
                        description: impact.2,
                        appear: appear,
                        delay: Double(index) * 0.15
                    )
                }
            }
            .padding(.horizontal, 24)
            
            Spacer()
        }
        .onAppear {
            withAnimation(.spring(response: 0.8, dampingFraction: 0.7)) {
                appear = true
            }
        }
    }
}

struct ImpactCard: View {
    let icon: String
    let title: String
    let description: String
    let appear: Bool
    let delay: Double
    
    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [.accentGreen, .accentBlue],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 60, height: 60)
                    .shadow(color: Color.accentGreen.opacity(0.4), radius: 12, x: 0, y: 6)
                
                Image(systemName: icon)
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(.white)
            }
            
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                
                Text(description)
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.8))
            }
            
            Spacer()
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(.white.opacity(0.2), lineWidth: 1)
                }
        }
        .opacity(appear ? 1 : 0)
        .offset(x: appear ? 0 : -50)
        .animation(.spring(response: 0.6, dampingFraction: 0.8).delay(delay), value: appear)
    }
}

// MARK: - Future Vision Slide
struct FutureVisionSlide: View {
    @State private var appear = false
    
    let visions = [
        ("lightbulb.fill", "Smart Bin Integration"),
        ("globe.fill", "Multi-language Support"),
        ("gamecontroller.fill", "Gamification & Rewards"),
        ("chart.line.uptrend.xyaxis", "Carbon Footprint Analytics")
    ]
    
    var body: some View {
        VStack(spacing: 32) {
            Spacer()
            
            ZStack {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [.accentGreen.opacity(0.2), .accentBlue.opacity(0.2)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 140 + CGFloat(index * 40))
                        .scaleEffect(appear ? 1 : 0.5)
                        .opacity(appear ? 0.3 : 0)
                        .animation(
                            .easeInOut(duration: 2)
                            .repeatForever(autoreverses: true)
                            .delay(Double(index) * 0.3),
                            value: appear
                        )
                }
                
                Image(systemName: "sparkles")
                    .font(.system(size: 80, weight: .bold))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.accentGreen, .accentBlue],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .scaleEffect(appear ? 1 : 0.5)
                    .rotationEffect(.degrees(appear ? 360 : 0))
            }
            .frame(height: 200)
            
            VStack(spacing: 16) {
                Text("Future Vision")
                    .font(.system(size: 36, weight: .bold))
                    .foregroundStyle(.white)
                    .opacity(appear ? 1 : 0)
                    .offset(y: appear ? 0 : 20)
                
                Text("What's coming next")
                    .font(.system(size: 16))
                    .foregroundStyle(.white.opacity(0.8))
                    .opacity(appear ? 1 : 0)
            }
            
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 16) {
                ForEach(Array(visions.enumerated()), id: \.offset) { index, vision in
                    VisionCard(
                        icon: vision.0,
                        title: vision.1,
                        appear: appear,
                        delay: Double(index) * 0.1
                    )
                }
            }
            .padding(.horizontal, 24)
            
            Spacer()
        }
        .onAppear {
            withAnimation(.spring(response: 0.8, dampingFraction: 0.7)) {
                appear = true
            }
        }
    }
}

struct VisionCard: View {
    let icon: String
    let title: String
    let appear: Bool
    let delay: Double
    
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 32, weight: .semibold))
                .foregroundStyle(
                    LinearGradient(
                        colors: [.accentGreen, .accentBlue],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            
            Text(title)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 120)
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(.white.opacity(0.2), lineWidth: 1)
                }
        }
        .opacity(appear ? 1 : 0)
        .scaleEffect(appear ? 1 : 0.8)
        .animation(.spring(response: 0.6, dampingFraction: 0.8).delay(delay), value: appear)
    }
}

// Continuing in next part due to length...
// MARK: - Custom Tab Bar
struct CustomTabBar: View {
    @Binding var selectedTab: Int
    var unreadCount: Int
    var namespace: Namespace.ID
    
    var body: some View {
        HStack(spacing: 0) {
            TabBarButton(
                title: "Scan",
                icon: "camera.viewfinder",
                isSelected: selectedTab == 0,
                namespace: namespace
            ) {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                    selectedTab = 0
                }
            }
            
            TabBarButton(
                title: "Results",
                icon: "leaf.fill",
                isSelected: selectedTab == 1,
                namespace: namespace
            ) {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                    selectedTab = 1
                }
            }
            
            TabBarButton(
                title: "History",
                icon: "clock.fill",
                isSelected: selectedTab == 2,
                namespace: namespace
            ) {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                    selectedTab = 2
                }
            }
            
            TabBarButton(
                title: "Profile",
                icon: "person.fill",
                badge: unreadCount > 0 ? "\(unreadCount)" : nil,
                isSelected: selectedTab == 3,
                namespace: namespace
            ) {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                    selectedTab = 3
                }
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 8)
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.3), .white.opacity(0.1)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                }
                .shadow(color: .black.opacity(0.2), radius: 20, x: 0, y: 10)
        }
    }
}

struct TabBarButton: View {
    let title: String
    let icon: String
    var badge: String? = nil
    let isSelected: Bool
    var namespace: Namespace.ID
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: icon)
                        .font(.system(size: 20, weight: .semibold))
                        .symbolEffect(.bounce, value: isSelected)
                    
                    if let badge {
                        Text(badge)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(4)
                            .background(Circle().fill(.red))
                            .offset(x: 8, y: -8)
                    }
                }
                
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .foregroundStyle(isSelected ? .white : .white.opacity(0.5))
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [.accentGreen, .accentBlue],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .matchedGeometryEffect(id: "selectedTab", in: namespace)
                        .shadow(color: Color.accentGreen.opacity(0.4), radius: 8, x: 0, y: 4)
                }
            }
        }
        .buttonStyle(.plain)
    }
}
struct ScanBackgroundGradient: View {
    @State private var animate = false
    
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(hue: 0.58, saturation: 0.45, brightness: 0.18),
                    Color(hue: 0.65, saturation: 0.35, brightness: 0.16),
                    Color(hue: 0.72, saturation: 0.40, brightness: 0.14)
                ],
                startPoint: animate ? .topLeading : .bottomTrailing,
                endPoint: animate ? .bottomTrailing : .topLeading
            )
            .animation(.easeInOut(duration: 8).repeatForever(autoreverses: true), value: animate)
            
            // Floating orbs
            GeometryReader { geo in
                ForEach(0..<15, id: \.self) { i in
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    Color.accentGreen.opacity(0.15),
                                    Color.accentBlue.opacity(0.1),
                                    Color.clear
                                ],
                                center: .center,
                                startRadius: 0,
                                endRadius: 50
                            )
                        )
                        .frame(width: CGFloat.random(in: 50...150))
                        .position(
                            x: CGFloat.random(in: 0...geo.size.width),
                            y: CGFloat.random(in: 0...geo.size.height)
                        )
                        .blur(radius: 10)
                }
            }
        }
        .onAppear {
            animate = true
        }
    }
}

// MARK: - StatsHeaderCard
struct StatsHeaderCard: View {
    var body: some View {
        HStack(spacing: 16) {
            StatBadge(icon: "leaf.fill", value: "42", label: "Scans", color: .accentGreen)
            StatBadge(icon: "chart.line.uptrend.xyaxis", value: "87%", label: "Avg Score", color: .accentBlue)
            StatBadge(icon: "flame.fill", value: "12", label: "Streak", color: .orange)
        }
        .padding(20)
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(.white.opacity(0.2), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.2), radius: 15, x: 0, y: 8)
        }
    }
}

struct StatBadge: View {
    let icon: String
    let value: String
    let label: String
    let color: Color
    
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(color)
            
            Text(value)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white)
            
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - QuickTipsCard
struct QuickTipsCard: View {
    let tips = [
        "💡 Clean items before recycling",
        "🔄 Remove labels and caps",
        "📦 Flatten cardboard boxes",
        "♻️ Check local recycling rules"
    ]
    
    @State private var currentTip = 0
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "lightbulb.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.yellow)
                
                Text("Quick Tip")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                
                Spacer()
                
                Text("\(currentTip + 1)/\(tips.count)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
            }
            
            Text(tips[currentTip])
                .font(.system(size: 15))
                .foregroundStyle(.white.opacity(0.9))
                .frame(maxWidth: .infinity, alignment: .leading)
                .transition(.asymmetric(
                    insertion: .move(edge: .trailing).combined(with: .opacity),
                    removal: .move(edge: .leading).combined(with: .opacity)
                ))
        }
        .padding(18)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(.white.opacity(0.2), lineWidth: 1)
                }
        }
        .onAppear {
            Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { _ in
                withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) {
                    currentTip = (currentTip + 1) % tips.count
                }
            }
        }
    }
}
//MARK: - Capture Camera View
struct CameraCaptureView: UIViewControllerRepresentable {
    @Environment(\.dismiss) private var dismiss
    @Binding var image: UIImage?

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.allowsEditing = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let parent: CameraCaptureView

        init(_ parent: CameraCaptureView) {
            self.parent = parent
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey : Any]
        ) {
            if let img = info[.originalImage] as? UIImage {
                parent.image = img
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

// MARK: - Enhanced Score Card
struct EnhancedResultCard: View {
    let result: AnalysisResult

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(result.itemName)
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)

                Spacer()

                Text("\(result.sustainabilityScore)%")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.accentGreen)
            }

            Text(result.category)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.accentBlue)

            Text(result.recommendation)
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.8))
                .lineLimit(3)
        }
        .padding(20)
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(.white.opacity(0.2), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.25),
                        radius: 14, x: 0, y: 8)
        }
    }
}

// MARK: - Enhanced Scan View
struct ScanView: View {
    @Environment(\.modelContext) private var modelContext
    @State private var pickerItem: PhotosPickerItem? = nil
    @State private var selectedImage: UIImage? = nil
    @State private var isAnalyzing: Bool = false
    @State private var analysisResult: AnalysisResult? = nil
    @State private var showCamera = false
    @State private var dragOffset: CGSize = .zero
    @State private var rotationAngle: Double = 0
    @State private var pulseAnimation = false
    
    @EnvironmentObject private var scanModel: ScanViewModel
    private let haptics = UINotificationFeedbackGenerator()

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 24) {
                    // Image Preview Card with advanced gestures
                    ZStack {
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [.cardTop, .cardBottom],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 28, style: .continuous)
                                    .strokeBorder(
                                        LinearGradient(
                                            colors: [.white.opacity(0.25), .white.opacity(0.05)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        ),
                                        lineWidth: 1.5
                                    )
                            }
                            .shadow(color: .black.opacity(0.25), radius: 24, x: 0, y: 12)
                            .frame(height: 320)

                        if let uiImage = selectedImage {
                            Image(uiImage: uiImage)
                                .resizable()
                                .scaledToFill()
                                .frame(height: 320)
                                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                                .padding(8)
                                .scaleEffect(1.0 + abs(dragOffset.height) / 1000)
                                .rotationEffect(.degrees(rotationAngle))
                                .offset(dragOffset)
                                .gesture(
                                    DragGesture()
                                        .onChanged { value in
                                            dragOffset = value.translation
                                            rotationAngle = Double(value.translation.width / 20)
                                        }
                                        .onEnded { _ in
                                            withAnimation(.spring(response: 0.5, dampingFraction: 0.6)) {
                                                dragOffset = .zero
                                                rotationAngle = 0
                                            }
                                        }
                                )
                                .transition(.scale(scale: 0.8).combined(with: .opacity))
                        } else {
                            VStack(spacing: 16) {
                                ZStack {
                                    Circle()
                                        .fill(
                                            LinearGradient(
                                                colors: [.accentGreen.opacity(0.3), .accentBlue.opacity(0.3)],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .frame(width: 120, height: 120)
                                        .scaleEffect(pulseAnimation ? 1.1 : 1.0)
                                        .opacity(pulseAnimation ? 0.5 : 1.0)
                                    
                                    Image(systemName: "photo.on.rectangle.angled")
                                        .font(.system(size: 52, weight: .semibold))
                                        .foregroundStyle(
                                            LinearGradient(
                                                colors: [.accentGreen, .accentBlue],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .symbolEffect(.pulse, options: .repeating)
                                }
                                
                                VStack(spacing: 6) {
                                    Text("Select an Image")
                                        .font(.title3.weight(.bold))
                                        .foregroundStyle(.white)
                                    
                                    Text("Choose from gallery or capture new")
                                        .font(.subheadline)
                                        .foregroundStyle(.white.opacity(0.7))
                                }
                            }
                        }
                    }
                    .onAppear {
                        withAnimation(.easeInOut(duration: 2).repeatForever(autoreverses: true)) {
                            pulseAnimation = true
                        }
                    }
                    
                    // Action Buttons with spring animations
                    HStack(spacing: 14) {
                        ActionButton(
                            icon: "camera.fill",
                            title: "Camera",
                            
                        ) {
                            showCamera = true
                        }
                        
                        PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
                            HStack(spacing: 8) {
                                Image(systemName: "photo.fill")
                                    .font(.system(size: 18, weight: .semibold))
                                Text("Gallery")
                                    .font(.system(size: 16, weight: .semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 56)
                            .foregroundStyle(.white)
                            .background {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [.accentGreen, .accentBlue],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .shadow(color: Color.accentGreen.opacity(0.3), radius: 12, x: 0, y: 6)
                            }
                        }
                        .buttonStyle(SpringButtonStyle())
                        .onChange(of: pickerItem) { oldValue, newValue in
                            Task { await loadImage(from: newValue) }
                        }
                    }
                    .sheet(isPresented: $showCamera) {
                        CameraCaptureView(image: $selectedImage)
                            .ignoresSafeArea()
                    }

                    // Analyze Button with advanced animation
                    Button {
                        Task { await analyzeSelectedImage() }
                    } label: {
                        ZStack {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: isAnalyzing
                                            ? [.accentGreen.opacity(0.8), .accentBlue.opacity(0.8)]
                                            : [.accentGreen, .accentBlue],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .overlay {
                                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                                        .strokeBorder(.white.opacity(0.2), lineWidth: 1)
                                }
                                .shadow(color: Color.accentGreen.opacity(isAnalyzing ? 0.5 : 0.4),
                                       radius: isAnalyzing ? 20 : 16,
                                       x: 0,
                                       y: isAnalyzing ? 12 : 8)
                            
                            HStack(spacing: 12) {
                                if isAnalyzing {
                                    ProgressView()
                                        .tint(.white)
                                        .scaleEffect(1.2)
                                } else {
                                    Image(systemName: "sparkles")
                                        .font(.system(size: 20, weight: .semibold))
                                        .symbolEffect(.variableColor.iterative.dimInactiveLayers, isActive: !isAnalyzing)
                                }
                                
                                Text(isAnalyzing ? "Analyzing..." : "Analyze Item")
                                    .font(.system(size: 18, weight: .bold))
                            }
                            .foregroundStyle(.white)
                        }
                        .frame(height: 64)
                    }
                    .buttonStyle(SpringButtonStyle())
                    .disabled(selectedImage == nil || isAnalyzing)
                    .opacity((selectedImage == nil || isAnalyzing) ? 0.6 : 1.0)
                    .scaleEffect((selectedImage == nil || isAnalyzing) ? 0.95 : 1.0)
                    .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isAnalyzing)
                    .animation(.spring(response: 0.3, dampingFraction: 0.7), value: selectedImage)

                    // Result Preview Card
                    if let result = analysisResult {
                        NavigationLink {
                            ResultView(preset: result)
                        } label: {
                            EnhancedResultCard(result: result)
                                .transition(
                                    .asymmetric(
                                        insertion: .move(edge: .bottom)
                                            .combined(with: .opacity)
                                            .combined(with: .scale(scale: 0.9)),
                                        removal: .move(edge: .top)
                                            .combined(with: .opacity)
                                    )
                                )
                        }
                        .buttonStyle(.plain)
                    }

                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
            .navigationTitle("")
            .toolbar {
                ToolbarItem(placement: .principal) {
                    AnimatedGradientTitle(text: "GreenLens")
                }
            }
        }
    }

    private func loadImage(from item: PhotosPickerItem?) async {
        guard let item else { return }
        do {
            if let data = try await item.loadTransferable(type: Data.self),
               let image = UIImage(data: data) {
                await MainActor.run {
                    withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) {
                        self.selectedImage = image
                    }
                    haptics.notificationOccurred(.success)
                }
            }
        } catch {
            print("Failed to load image: \(error)")
        }
    }

    private func analyzeSelectedImage() async {
        guard let _ = selectedImage else { return }
        await MainActor.run { isAnalyzing = true }
        haptics.notificationOccurred(.warning)
        
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        
        let mock = AnalysisResult(
            itemName: "Plastic Bottle",
            category: "Recyclable",
            recommendation: "Rinse thoroughly and place in the recycling bin. Remove the cap if required by your local recycling rules. This item is 100% recyclable.",
            sustainabilityScore: 82
        )
        
        await MainActor.run {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.7)) {
                self.analysisResult = mock
                self.scanModel.lastResult = mock
                self.isAnalyzing = false
            }
            haptics.notificationOccurred(.success)
            
            let newItem = Item(timestamp: Date())
            modelContext.insert(newItem)
        }
    }
}


// MARK: - Result View
struct ResultView: View {
    var preset: AnalysisResult? = nil
    @EnvironmentObject private var scanModel: ScanViewModel
    @State private var animateIn = false
    @State private var shareSheet: ShareSheet?
    
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 24) {
                if let result = preset ?? scanModel.lastResult {
                    EnhancedResultHeader(result: result)
                        .opacity(animateIn ? 1 : 0)
                        .offset(y: animateIn ? 0 : 20)
                        .animation(.spring(response: 0.6, dampingFraction: 0.8).delay(0.1), value: animateIn)
                    
                    EnhancedRecommendationView(text: result.recommendation)
                        .opacity(animateIn ? 1 : 0)
                        .offset(y: animateIn ? 0 : 20)
                        .animation(.spring(response: 0.6, dampingFraction: 0.8).delay(0.2), value: animateIn)
                    
                    EnhancedScoreView(score: result.sustainabilityScore)
                        .opacity(animateIn ? 1 : 0)
                        .offset(y: animateIn ? 0 : 20)
                        .animation(.spring(response: 0.6, dampingFraction: 0.8).delay(0.3), value: animateIn)
                    
                    ImpactSummaryCard(score: result.sustainabilityScore)
                        .opacity(animateIn ? 1 : 0)
                        .offset(y: animateIn ? 0 : 20)
                        .animation(.spring(response: 0.6, dampingFraction: 0.8).delay(0.4), value: animateIn)
                    
                    // Share Button
                    Button {
                        shareResult(result)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 18, weight: .semibold))
                            Text("Share Result")
                                .font(.system(size: 16, weight: .bold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(.ultraThinMaterial)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                                        .strokeBorder(.white.opacity(0.2), lineWidth: 1)
                                }
                        }
                    }
                    .buttonStyle(SpringButtonStyle())
                    .opacity(animateIn ? 1 : 0)
                    .animation(.spring(response: 0.6, dampingFraction: 0.8).delay(0.5), value: animateIn)
                } else {
                    ContentUnavailableView {
                        Label("No Results Yet", systemImage: "leaf")
                    } description: {
                        Text("Scan an item to view sustainability guidance")
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .background {
            AnimatedBackground()
                .ignoresSafeArea()
        }
        .navigationTitle("Analysis")
        .navigationBarTitleDisplayMode(.large)
        .onAppear {
            animateIn = true
        }
        .sheet(item: $shareSheet) { sheet in
            sheet.view
        }
    }
    
    private func shareResult(_ result: AnalysisResult) {
        let text = """
        🌱 GreenLens Sustainability Report
        
        Item: \(result.itemName)
        Category: \(result.category)
        Sustainability Score: \(result.sustainabilityScore)%
        
        \(result.recommendation)
        
        Join me in making sustainable choices with GreenLens! 🌍
        """
        
        shareSheet = ShareSheet(activityItems: [text])
    }
}

struct ShareSheet: Identifiable {
    let id = UUID()
    let activityItems: [Any]
    
    var view: some View {
        ActivityViewController(activityItems: activityItems)
    }
}

struct ActivityViewController: UIViewControllerRepresentable {
    let activityItems: [Any]
    
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }
    
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

// MARK: - Enhanced Components
struct EnhancedResultHeader: View {
    let result: AnalysisResult
    @State private var rotate = false
    
    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [.accentBlue, .accentGreen],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 80, height: 80)
                    .shadow(color: Color.accentBlue.opacity(0.4), radius: 12, x: 0, y: 6)
                
                Image(systemName: categoryIcon(for: result.category))
                    .font(.system(size: 36, weight: .semibold))
                    .foregroundStyle(.white)
                    .rotationEffect(.degrees(rotate ? 360 : 0))
            }
            
            VStack(alignment: .leading, spacing: 6) {
                Text(result.itemName)
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(.white)
                
                HStack(spacing: 8) {
                    Capsule()
                        .fill(categoryColor(for: result.category))
                        .frame(width: 8, height: 8)
                    
                    Text(result.category)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.8))
                }
            }
            
            Spacer()
        }
        .padding(20)
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.3), .white.opacity(0.1)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                }
                .shadow(color: .black.opacity(0.2), radius: 16, x: 0, y: 8)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.5)) {
                rotate = true
            }
        }
    }
    
    private func categoryIcon(for category: String) -> String {
        switch category.lowercased() {
        case "recyclable": return "arrow.triangle.2.circlepath"
        case "compostable": return "leaf.fill"
        case "reusable": return "arrow.clockwise"
        default: return "recycle"
        }
    }
    
    private func categoryColor(for category: String) -> Color {
        switch category.lowercased() {
        case "recyclable": return .accentGreen
        case "compostable": return .green
        case "reusable": return .accentBlue
        default: return .white
        }
    }
}

struct EnhancedRecommendationView: View {
    let text: String
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "lightbulb.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.accentGreen)
                
                Text("Recommendation")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
            }
            
            Text(text)
                .font(.system(size: 16))
                .foregroundStyle(.white.opacity(0.9))
                .lineSpacing(6)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [.accentGreen.opacity(0.5), .accentGreen.opacity(0.2)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.5
                        )
                }
        }
    }
}

struct EnhancedScoreView: View {
    let score: Int
    @State private var animateScore = false
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Image(systemName: "chart.bar.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.accentBlue)
                
                Text("Sustainability Score")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
            }
            
            HStack(alignment: .center, spacing: 16) {
                ZStack {
                    Circle()
                        .stroke(.white.opacity(0.2), lineWidth: 12)
                        .frame(width: 120, height: 120)
                    
                    Circle()
                        .trim(from: 0, to: animateScore ? CGFloat(score) / 100 : 0)
                        .stroke(
                            LinearGradient(
                                colors: [.accentGreen, .accentBlue],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            style: StrokeStyle(lineWidth: 12, lineCap: .round)
                        )
                        .frame(width: 120, height: 120)
                        .rotationEffect(.degrees(-90))
                        .animation(.spring(response: 1.2, dampingFraction: 0.7), value: animateScore)
                    
                    VStack(spacing: 2) {
                        Text("\(score)")
                            .font(.system(size: 36, weight: .bold))
                            .foregroundStyle(.white)
                            .monospacedDigit()
                        
                        Text("/ 100")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
                
                VStack(alignment: .leading, spacing: 8) {
                    ScoreIndicator(label: "Recyclability", value: score > 80 ? "High" : score > 60 ? "Medium" : "Low", color: .accentGreen)
                    ScoreIndicator(label: "Impact", value: score > 80 ? "Low" : score > 60 ? "Medium" : "High", color: .accentBlue)
                    ScoreIndicator(label: "Ease", value: "Simple", color: .white)
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [.accentBlue.opacity(0.5), .accentBlue.opacity(0.2)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.5
                        )
                }
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                animateScore = true
            }
        }
    }
}

struct ScoreIndicator: View {
    let label: String
    let value: String
    let color: Color
    
    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            
            Text(label)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))
            
            Spacer()
            
            Text(value)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
        }
    }
}

struct ImpactSummaryCard: View {
    let score: Int
    
    var carbonSaved: String {
        String(format: "%.1f", Double(score) * 0.028) + "kg"
    }
    
    var waterSaved: String {
        String(format: "%.0f", Double(score) * 0.18) + "L"
    }
    
    var energySaved: String {
        String(format: "%.1f", Double(score) * 0.009) + "kWh"
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "globe.americas.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                
                Text("Environmental Impact")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
            }
            
            HStack(spacing: 12) {
                ImpactStat(icon: "tree.fill", value: carbonSaved, label: "CO₂ Saved")
                ImpactStat(icon: "drop.fill", value: waterSaved, label: "Water Saved")
                ImpactStat(icon: "bolt.fill", value: energySaved, label: "Energy Saved")
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [.accentGreen.opacity(0.3), .accentBlue.opacity(0.3)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(.white.opacity(0.2), lineWidth: 1)
                }
        }
    }
}

struct ImpactStat: View {
    let icon: String
    let value: String
    let label: String
    
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)
            
            Text(value)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
            
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - History View
struct HistoryView: View {
    @EnvironmentObject private var scanModel: ScanViewModel
    @Environment(\.modelContext) private var modelContext
    @State private var animateList = false
    @State private var searchText = ""
    
    var filteredHistory: [ScanHistory] {
        if searchText.isEmpty {
            return scanModel.scanHistory
        } else {
            return scanModel.scanHistory.filter {
                $0.itemName.localizedCaseInsensitiveContains(searchText) ||
                $0.category.localizedCaseInsensitiveContains(searchText)
            }
        }
    }
    
    var body: some View {
        NavigationStack {
            ZStack {
                AnimatedBackground()
                    .ignoresSafeArea()
                
                VStack(spacing: 0) {
                    // Search Bar
                    HStack(spacing: 12) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.white.opacity(0.6))
                        
                        TextField("Search history...", text: $searchText)
                            .foregroundStyle(.white)
                    }
                    .padding(16)
                    .background {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(.ultraThinMaterial)
                            .overlay {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(.white.opacity(0.2), lineWidth: 1)
                            }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    
                    ScrollView(showsIndicators: false) {
                        LazyVStack(spacing: 12) {
                            if filteredHistory.isEmpty {
                                ContentUnavailableView {
                                    Label(searchText.isEmpty ? "No History" : "No Results", systemImage: "clock")
                                } description: {
                                    Text(searchText.isEmpty ? "Your scanned items will appear here" : "Try a different search term")
                                }
                                .padding(.top, 100)
                            } else {
                                ForEach(Array(filteredHistory.enumerated()), id: \.element.id) { index, item in
                                    HistoryCard(item: item)
                                        .opacity(animateList ? 1 : 0)
                                        .offset(y: animateList ? 0 : 20)
                                        .animation(
                                            .spring(response: 0.5, dampingFraction: 0.8)
                                                .delay(Double(index) * 0.05),
                                            value: animateList
                                        )
                                }
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 16)
                    }
                }
            }
            .navigationTitle("History")
            .navigationBarTitleDisplayMode(.large)
            .onAppear {
                scanModel.loadHistory(context: modelContext)
                animateList = true
            }
        }
    }
}

struct HistoryCard: View {
    let item: ScanHistory
    @State private var pressed = false
    
    var body: some View {
        NavigationLink {
            HistoryDetailView(item: item)
        } label: {
            HStack(spacing: 14) {
                // Thumbnail or Icon
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [.accentBlue, .accentGreen],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 60, height: 60)
                        .shadow(color: Color.accentBlue.opacity(0.3), radius: 8, x: 0, y: 4)
                    
                    if let imageData = item.imageData, let uiImage = UIImage(data: imageData) {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 60, height: 60)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    } else {
                        Image(systemName: "leaf.fill")
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
                
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.itemName)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                    
                    HStack(spacing: 8) {
                        Text(item.category)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.accentGreen)
                        
                        Circle()
                            .fill(.white.opacity(0.4))
                            .frame(width: 3, height: 3)
                        
                        Text(item.timestamp, style: .relative)
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    
                    HStack(spacing: 4) {
                        Image(systemName: "chart.bar.fill")
                            .font(.system(size: 10))
                        Text("\(item.sustainabilityScore)%")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(.white.opacity(0.8))
                }
                
                Spacer()
                
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.4))
            }
            .padding(16)
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(.white.opacity(0.2), lineWidth: 1)
                    }
            }
            .scaleEffect(pressed ? 0.97 : 1.0)
        }
        .buttonStyle(.plain)
    }
}
struct HistoryDetailView: View {
    let item: ScanHistory
    @State private var animateIn = false
    
    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 24) {
                // Image if available
                if let imageData = item.imageData, let uiImage = UIImage(data: imageData) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 300)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .strokeBorder(.white.opacity(0.2), lineWidth: 1)
                        }
                        .shadow(color: .black.opacity(0.3), radius: 20, x: 0, y: 10)
                        .opacity(animateIn ? 1 : 0)
                        .scaleEffect(animateIn ? 1 : 0.9)
                }
                
                // Details
                let result = AnalysisResult(
                    itemName: item.itemName,
                    category: item.category,
                    recommendation: item.recommendation,
                    sustainabilityScore: item.sustainabilityScore
                )
                
                EnhancedResultHeader(result: result)
                    .opacity(animateIn ? 1 : 0)
                    .offset(y: animateIn ? 0 : 20)
                
                EnhancedRecommendationView(text: item.recommendation)
                    .opacity(animateIn ? 1 : 0)
                    .offset(y: animateIn ? 0 : 20)
                
                EnhancedScoreView(score: item.sustainabilityScore)
                    .opacity(animateIn ? 1 : 0)
                    .offset(y: animateIn ? 0 : 20)
                
                ImpactSummaryCard(score: item.sustainabilityScore)
                    .opacity(animateIn ? 1 : 0)
                    .offset(y: animateIn ? 0 : 20)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .background {
            AnimatedBackground()
                .ignoresSafeArea()
        }
        .navigationTitle("Scan Details")
        .navigationBarTitleDisplayMode(.large)
        .onAppear {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) {
                animateIn = true
            }
        }
    }
}

// Continuing in Part 4...

// MARK: - Profile View
struct ProfileView: View {
    @EnvironmentObject private var notificationManager: NotificationManager
    @EnvironmentObject private var settingsManager: SettingsManager
    @EnvironmentObject private var authViewModel: AuthViewModel
    @State private var animateIn = false
    @State private var showNotifications = false
    @State private var showSettings = false
    @State private var showLogoutAlert = false
    
    var body: some View {
        NavigationStack {
            ZStack {
                AnimatedBackground()
                    .ignoresSafeArea()
                
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 24) {
                        // Profile Header
                        VStack(spacing: 16) {
                            ZStack {
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: [.accentGreen, .accentBlue],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .frame(width: 110, height: 110)
                                    .shadow(color: Color.accentGreen.opacity(0.5), radius: 25, x: 0, y: 12)
                                    .scaleEffect(animateIn ? 1 : 0.8)
                                
                                if authViewModel.isGuest {
                                    Image(systemName: "person.fill.questionmark")
                                        .font(.system(size: 50, weight: .semibold))
                                        .foregroundStyle(.white)
                                } else {
                                    Text(authViewModel.currentUser?.name.prefix(1).uppercased() ?? "U")
                                        .font(.system(size: 48, weight: .bold))
                                        .foregroundStyle(.white)
                                }
                            }
                            
                            VStack(spacing: 6) {
                                Text(authViewModel.isGuest ? "Guest User" : authViewModel.currentUser?.name ?? "Utkarsh Kushwaha")
                                    .font(.system(size: 26, weight: .bold))
                                    .foregroundStyle(.white)
                                
                                Text(authViewModel.isGuest ? "Exploring GreenLens" : authViewModel.currentUser?.email ?? "utkarshkhampar@gmail.com")
                                    .font(.system(size: 15))
                                    .foregroundStyle(.white.opacity(0.7))
                            }
                            .opacity(animateIn ? 1 : 0)
                            .offset(y: animateIn ? 0 : 10)
                        }
                        .padding(.top, 20)
                        
                        // Stats Section (only for logged in users)
                        if !authViewModel.isGuest, let user = authViewModel.currentUser {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Your Impact")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 4)
                                
                                HStack(spacing: 12) {
                                    StatCard(icon: "leaf.fill", value: "\(user.totalScans)", label: "Items Scanned")
                                    StatCard(icon: "checkmark.circle.fill", value: "\(user.recycledItems)", label: "Recycled")
                                    StatCard(icon: "chart.line.uptrend.xyaxis", value: "\(Int(user.averageScore))%", label: "Score Avg")
                                }
                            }
                            .opacity(animateIn ? 1 : 0)
                            .offset(y: animateIn ? 0 : 20)
                            .animation(.spring(response: 0.6, dampingFraction: 0.8).delay(0.2), value: animateIn)
                        }
                        
                        // Upgrade Card (for guest users)
                        if authViewModel.isGuest {
                            Button {
                                authViewModel.logout()
                            } label: {
                                HStack(spacing: 14) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(.white.opacity(0.2))
                                            .frame(width: 52, height: 52)
                                        
                                        Image(systemName: "person.badge.plus.fill")
                                            .font(.system(size: 24, weight: .semibold))
                                            .foregroundStyle(.white)
                                    }
                                    
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("Create an Account")
                                            .font(.system(size: 17, weight: .bold))
                                            .foregroundStyle(.white)
                                        
                                        Text("Save your progress and unlock premium features")
                                            .font(.system(size: 13))
                                            .foregroundStyle(.white.opacity(0.8))
                                    }
                                    
                                    Spacer()
                                    
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(.white.opacity(0.5))
                                }
                                .padding(18)
                                .background {
                                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: [.accentGreen, .accentBlue],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .shadow(color: Color.accentGreen.opacity(0.4), radius: 16, x: 0, y: 8)
                                }
                            }
                            .buttonStyle(SpringButtonStyle())
                            .opacity(animateIn ? 1 : 0)
                            .offset(y: animateIn ? 0 : 20)
                            .animation(.spring(response: 0.6, dampingFraction: 0.8).delay(0.1), value: animateIn)
                        }
                        
                        // Menu Options
                        VStack(spacing: 12) {
                            ProfileMenuItem(
                                icon: "bell.fill",
                                title: "Notifications",
                                badge: notificationManager.unreadCount > 0 ? "\(notificationManager.unreadCount)" : nil
                            ) {
                                showNotifications = true
                            }
                            
                            ProfileMenuItem(icon: "gear", title: "Settings") {
                                showSettings = true
                            }
                            
                            ProfileMenuItem(icon: "chart.bar.fill", title: "Statistics") {}
                            ProfileMenuItem(icon: "questionmark.circle.fill", title: "Help & Support") {}
                            ProfileMenuItem(icon: "doc.text.fill", title: "Terms & Privacy") {}
                            ProfileMenuItem(icon: "star.fill", title: "Rate GreenLens") {}
                        }
                        .opacity(animateIn ? 1 : 0)
                        .offset(y: animateIn ? 0 : 20)
                        .animation(.spring(response: 0.6, dampingFraction: 0.8).delay(0.3), value: animateIn)
                        
                        // Logout Button
                        Button {
                            showLogoutAlert = true
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: authViewModel.isGuest ? "arrow.backward.circle.fill" : "arrow.right.square.fill")
                                    .font(.system(size: 18, weight: .semibold))
                                Text(authViewModel.isGuest ? "Back to Login" : "Sign Out")
                                    .font(.system(size: 16, weight: .semibold))
                            }
                            .foregroundStyle(.red.opacity(0.9))
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .background {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(.white.opacity(0.1))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .strokeBorder(.red.opacity(0.3), lineWidth: 1)
                                    }
                            }
                        }
                        .buttonStyle(SpringButtonStyle())
                        .opacity(animateIn ? 1 : 0)
                        .animation(.spring(response: 0.6, dampingFraction: 0.8).delay(0.4), value: animateIn)
                        
                        // App Version
                        VStack(spacing: 4) {
                            Text("GreenLens")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.5))
                            
                            Text("Version \(settingsManager.appVersion) (\(settingsManager.buildNumber))")
                                .font(.system(size: 12))
                                .foregroundStyle(.white.opacity(0.4))
                        }
                        .padding(.top, 8)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                }
            }
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.large)
            .onAppear {
                animateIn = true
            }
            .sheet(isPresented: $showNotifications) {
                NotificationsView()
                    .environmentObject(notificationManager)
                    .environmentObject(settingsManager)
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
                    .environmentObject(settingsManager)
            }
            .alert("Sign Out", isPresented: $showLogoutAlert) {
                Button("Cancel", role: .cancel) {}
                Button("Sign Out", role: .destructive) {
                    authViewModel.logout()
                }
            } message: {
                Text(authViewModel.isGuest ? "Return to login screen?" : "Are you sure you want to sign out?")
            }
        }
    }
}

struct StatCard: View {
    let icon: String
    let value: String
    let label: String
    
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(
                    LinearGradient(
                        colors: [.accentGreen, .accentBlue],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            
            Text(value)
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(.white)
            
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(.white.opacity(0.2), lineWidth: 1)
                }
        }
    }
}

struct ProfileMenuItem: View {
    let icon: String
    let title: String
    var badge: String? = nil
    var action: () -> Void = {}
    @State private var pressed = false
    
    var body: some View {
        Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
                pressed = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
                    pressed = false
                }
            }
            let haptics = UIImpactFeedbackGenerator(style: .light)
            haptics.impactOccurred()
            action()
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(.white.opacity(0.15))
                        .frame(width: 42, height: 42)
                    
                    Image(systemName: icon)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                }
                
                Text(title)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.white)
                
                Spacer()
                
                if let badge {
                    Text(badge)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background {
                            Capsule()
                                .fill(Color.red)
                        }
                }
                
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.4))
            }
            .padding(16)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(.white.opacity(0.2), lineWidth: 1)
                    }
            }
            .scaleEffect(pressed ? 0.97 : 1.0)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Notifications View
struct NotificationsView: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject private var notificationManager: NotificationManager
    @EnvironmentObject private var settingsManager: SettingsManager
    @State private var animateIn = false
    
    var body: some View {
        NavigationStack {
            ZStack {
                AnimatedBackground()
                    .ignoresSafeArea()
                
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 12) {
                        if notificationManager.notifications.isEmpty {
                            ContentUnavailableView {
                                Label("No Notifications", systemImage: "bell.slash.fill")
                            } description: {
                                Text("You're all caught up! 🎉")
                            }
                            .padding(.top, 100)
                        } else {
                            ForEach(Array(notificationManager.notifications.enumerated()), id: \.element.id) { index, notification in
                                NotificationCard(notification: notification)
                                    .environmentObject(notificationManager)
                                    .environmentObject(settingsManager)
                                    .opacity(animateIn ? 1 : 0)
                                    .offset(y: animateIn ? 0 : 20)
                                    .animation(
                                        .spring(response: 0.5, dampingFraction: 0.8)
                                            .delay(Double(index) * 0.05),
                                        value: animateIn
                                    )
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                }
            }
            .navigationTitle("Notifications")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 28))
                            .foregroundStyle(.white.opacity(0.8))
                            .symbolRenderingMode(.hierarchical)
                    }
                }
                
                if !notificationManager.notifications.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Clear All") {
                            withAnimation {
                                notificationManager.markAllAsRead()
                            }
                        }
                        .foregroundStyle(.accentGreen)
                        .fontWeight(.semibold)
                    }
                }
            }
            .onAppear {
                animateIn = true
            }
        }
    }
}

struct NotificationCard: View {
    let notification: AppNotification
    @EnvironmentObject private var notificationManager: NotificationManager
    @EnvironmentObject private var settingsManager: SettingsManager
    @State private var pressed = false
    
    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: notification.type.colors,
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 56, height: 56)
                    .shadow(color: notification.type.colors[0].opacity(0.3), radius: 8, x: 0, y: 4)
                
                Image(systemName: notification.type.icon)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.white)
            }
            
            VStack(alignment: .leading, spacing: 6) {
                Text(notification.title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                
                Text(notification.message)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(2)
                
                Text(notification.timestamp, style: .relative)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.6))
            }
            
            Spacer()
            
            if !notification.isRead {
                Circle()
                    .fill(.accentGreen)
                    .frame(width: 10, height: 10)
            }
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(
                            notification.isRead ? Color.white.opacity(0.2) : Color.accentGreen.opacity(0.3),
                            lineWidth: notification.isRead ? 1 : 2
                        )
                }
        }
        .scaleEffect(pressed ? 0.97 : 1.0)
        .onTapGesture {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
                pressed = true
            }
            notificationManager.markAsRead(notification)
            if settingsManager.hapticFeedback {
                let haptics = UIImpactFeedbackGenerator(style: .light)
                haptics.impactOccurred()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
                    pressed = false
                }
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                withAnimation {
                    notificationManager.deleteNotification(notification)
                }
            } label: {
                Label("Delete", systemImage: "trash.fill")
            }
        }
    }
}

// MARK: - Settings View
struct SettingsView: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject private var settingsManager: SettingsManager
    @State private var animateIn = false
    @State private var showResetAlert = false
    
    var body: some View {
        NavigationStack {
            ZStack {
                AnimatedBackground()
                    .ignoresSafeArea()
                
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 24) {
                        // General Settings
                        SettingsSection(title: "General") {
                            SettingsToggle(
                                icon: "bell.fill",
                                title: "Push Notifications",
                                isOn: $settingsManager.notificationsEnabled,
                                color: .accentGreen
                            )
                            
                            Divider().background(.white.opacity(0.1))
                            
                            SettingsToggle(
                                icon: "moon.fill",
                                title: "Dark Mode",
                                isOn: $settingsManager.darkModeEnabled,
                                color: .indigo
                            )
                            
                            Divider().background(.white.opacity(0.1))
                            
                            SettingsToggle(
                                icon: "hand.tap.fill",
                                title: "Haptic Feedback",
                                isOn: $settingsManager.hapticFeedback,
                                color: .purple
                            )
                            
                            Divider().background(.white.opacity(0.1))
                            
                            SettingsToggle(
                                icon: "speaker.wave.3.fill",
                                title: "Sound Effects",
                                isOn: $settingsManager.soundEnabled,
                                color: .orange
                            )
                        }
                        
                        // Scan Settings
                        SettingsSection(title: "Scanning") {
                            SettingsToggle(
                                icon: "arrow.down.circle.fill",
                                title: "Auto-save Scans",
                                isOn: $settingsManager.autoSave,
                                color: .green
                            )
                            
                            Divider().background(.white.opacity(0.1))
                            
                            SettingsPicker(
                                icon: "camera.fill",
                                title: "Camera Quality",
                                selection: $settingsManager.cameraQuality,
                                options: ["low", "medium", "high"],
                                color: .blue
                            )
                        }
                        
                        // Privacy & Security
                        SettingsSection(title: "Privacy & Security") {
                            SettingsToggle(
                                icon: "chart.bar.fill",
                                title: "Share Analytics",
                                isOn: $settingsManager.shareAnalytics,
                                color: .red
                            )
                            
                            Divider().background(.white.opacity(0.1))
                            
                            SettingsToggle(
                                icon: "faceid",
                                title: "Biometric Login",
                                isOn: $settingsManager.biometricEnabled,
                                color: .cyan
                            )
                        }
                        
                        // About
                        SettingsSection(title: "About") {
                            SettingsRow(
                                icon: "info.circle.fill",
                                title: "App Version",
                                value: settingsManager.appVersion,
                                color: .gray
                            )
                            
                            Divider().background(.white.opacity(0.1))
                            
                            SettingsRow(
                                icon: "hammer.fill",
                                title: "Build Number",
                                value: settingsManager.buildNumber,
                                color: .gray
                            )
                            
                            Divider().background(.white.opacity(0.1))
                            
                            SettingsButton(icon: "envelope.fill", title: "Contact Support", color: .accentGreen) {
                                // Open email
                            }
                            
                            Divider().background(.white.opacity(0.1))
                            
                            SettingsButton(icon: "star.fill", title: "Rate App", color: .yellow) {
                                // Open App Store
                            }
                        }
                        
                        // Reset Button
                        Button {
                            showResetAlert = true
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "arrow.counterclockwise.circle.fill")
                                    .font(.system(size: 18, weight: .semibold))
                                Text("Reset to Defaults")
                                    .font(.system(size: 16, weight: .semibold))
                            }
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .background {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(.white.opacity(0.1))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .strokeBorder(.red.opacity(0.3), lineWidth: 1)
                                    }
                            }
                        }
                        .buttonStyle(SpringButtonStyle())
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                    .opacity(animateIn ? 1 : 0)
                    .offset(y: animateIn ? 0 : 20)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                    .foregroundStyle(.accentGreen)
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                withAnimation(.spring(response: 0.6, dampingFraction: 0.8).delay(0.1)) {
                    animateIn = true
                }
            }
            .alert("Reset Settings", isPresented: $showResetAlert) {
                Button("Cancel", role: .cancel) {}
                Button("Reset", role: .destructive) {
                    settingsManager.resetToDefaults()
                }
            } message: {
                Text("Are you sure you want to reset all settings to their default values?")
            }
        }
    }
}

struct SettingsSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
                .textCase(.uppercase)
                .padding(.horizontal, 4)
            
            VStack(spacing: 0) {
                content
            }
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(.white.opacity(0.2), lineWidth: 1)
                    }
            }
        }
    }
}

struct SettingsToggle: View {
    let icon: String
    let title: String
    @Binding var isOn: Bool
    let color: Color
    
    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(color.opacity(0.2))
                    .frame(width: 38, height: 38)
                
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(color)
            }
            
            Text(title)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.white)
            
            Spacer()
            
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .tint(.accentGreen)
        }
        .padding(16)
    }
}

struct SettingsPicker: View {
    let icon: String
    let title: String
    @Binding var selection: String
    let options: [String]
    let color: Color
    
    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(color.opacity(0.2))
                    .frame(width: 38, height: 38)
                
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(color)
            }
            
            Text(title)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.white)
            
            Spacer()
            
            Picker("", selection: $selection) {
                ForEach(options, id: \.self) { option in
                    Text(option.capitalized).tag(option)
                }
            }
            .pickerStyle(.menu)
            .tint(.accentGreen)
        }
        .padding(16)
    }
}

struct SettingsRow: View {
    let icon: String
    let title: String
    let value: String
    let color: Color
    
    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(color.opacity(0.2))
                    .frame(width: 38, height: 38)
                
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(color)
            }
            
            Text(title)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.white)
            
            Spacer()
            
            Text(value)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
        }
        .padding(16)
    }
}

struct SettingsButton: View {
    let icon: String
    let title: String
    let color: Color
    var action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(color.opacity(0.2))
                        .frame(width: 38, height: 38)
                    
                    Image(systemName: icon)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(color)
                }
                
                Text(title)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.white)
                
                Spacer()
                
                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.4))
            }
            .padding(16)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Supporting Models
struct AnalysisResult: Identifiable, Hashable {
    let id = UUID()
    let itemName: String
    let category: String
    let recommendation: String
    let sustainabilityScore: Int
}

struct AppNotification: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    let type: NotificationType
    let timestamp: Date
    var isRead: Bool = false
}

enum NotificationType {
    case achievement
    case update
    case report
    
    var icon: String {
        switch self {
        case .achievement: return "trophy.fill"
        case .update: return "sparkles"
        case .report: return "chart.bar.fill"
        }
    }
    
    var colors: [Color] {
        switch self {
        case .achievement: return [.yellow, .orange]
        case .update: return [.accentGreen, .accentBlue]
        case .report: return [.purple, .pink]
        }
    }
}

// MARK: - Animation Components
struct AnimatedBackground: View {
    @State private var move = false
    
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [.bgTop, .bgMiddle, .bgBottom],
                startPoint: move ? .topLeading : .bottomTrailing,
                endPoint: move ? .bottomTrailing : .topLeading
            )
            .animation(.easeInOut(duration: 8).repeatForever(autoreverses: true), value: move)
            .onAppear { move.toggle() }
            
            GeometryReader { geo in
                ForEach(0..<20, id: \.self) { i in
                    FloatingParticle(index: i, size: geo.size)
                }
            }
        }
    }
}

struct FloatingParticle: View {
    let index: Int
    let size: CGSize
    @State private var offset: CGSize = .zero
    @State private var opacity: Double = 0
    
    var body: some View {
        Circle()
            .fill(.white.opacity(0.05))
            .frame(width: CGFloat.random(in: 20...60))
            .offset(offset)
            .opacity(opacity)
            .onAppear {
                let randomX = CGFloat.random(in: 0...size.width)
                let randomY = CGFloat.random(in: 0...size.height)
                offset = CGSize(width: randomX, height: randomY)
                
                withAnimation(
                    .easeInOut(duration: Double.random(in: 8...15))
                    .repeatForever(autoreverses: true)
                    .delay(Double.random(in: 0...2))
                ) {
                    offset = CGSize(
                        width: CGFloat.random(in: 0...size.width),
                        height: CGFloat.random(in: 0...size.height)
                    )
                    opacity = Double.random(in: 0.3...0.6)
                }
            }
    }
}

struct AnimatedGradientTitle: View {
    let text: String
    @State private var animateGradient = false
    
    var body: some View {
        Text(text)
            .font(.system(size: 24, weight: .bold))
            .foregroundStyle(
                LinearGradient(
                    colors: [.accentGreen, .accentBlue, .accentGreen],
                    startPoint: animateGradient ? .leading : .trailing,
                    endPoint: animateGradient ? .trailing : .leading
                )
            )
            .onAppear {
                withAnimation(.linear(duration: 3).repeatForever(autoreverses: true)) {
                    animateGradient.toggle()
                }
            }
    }
}

// MARK: - Button Styles
struct SpringButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

struct ScaleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1.0)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

// MARK: - Color Extensions
extension Color {
    static let accentGreen = Color(hue: 0.35, saturation: 0.75, brightness: 0.65)
    static let accentBlue = Color(hue: 0.58, saturation: 0.70, brightness: 0.75)
    static let bgTop = Color(hue: 0.64, saturation: 0.35, brightness: 0.16)
    static let bgMiddle = Color(hue: 0.78, saturation: 0.30, brightness: 0.18)
    static let bgBottom = Color(hue: 0.90, saturation: 0.35, brightness: 0.20)
    static let cardTop = Color.white.opacity(0.12)
    static let cardBottom = Color.white.opacity(0.06)
}

extension ShapeStyle where Self == Color {
    static var accentGreen: Color { Color(hue: 0.35, saturation: 0.75, brightness: 0.65) }
    static var accentBlue: Color { Color(hue: 0.58, saturation: 0.70, brightness: 0.75) }
    static var bgTop: Color { Color(hue: 0.64, saturation: 0.35, brightness: 0.16) }
    static var bgMiddle: Color { Color(hue: 0.78, saturation: 0.30, brightness: 0.18) }
    static var bgBottom: Color { Color(hue: 0.90, saturation: 0.35, brightness: 0.20) }
    static var cardTop: Color { Color.white.opacity(0.12) }
    static var cardBottom: Color { Color.white.opacity(0.06) }
}

#Preview {
    ContentView()
        .modelContainer(for: [User.self, ScanHistory.self], inMemory: true)
}

import Foundation
import OSLog
import SwiftUI
// MARK: - Logger Configuration

/// Comprehensive logging system for GreenLens
/// Provides structured logging with categories, levels, persistence, and analytics
class GreenLensLogger {
    
    // MARK: - Singleton
    static let shared = GreenLensLogger()
    
    // MARK: - Log Levels
    enum LogLevel: Int, Comparable, CaseIterable, Codable {
        case verbose = 0
        case debug = 1
        case info = 2
        case warning = 3
        case error = 4
        case critical = 5
        
        var emoji: String {
            switch self {
            case .verbose: return "💬"
            case .debug: return "🔍"
            case .info: return "ℹ️"
            case .warning: return "⚠️"
            case .error: return "❌"
            case .critical: return "🚨"
            }
        }
        
        var osLogType: OSLogType {
            switch self {
            case .verbose, .debug: return .debug
            case .info: return .info
            case .warning: return .default
            case .error: return .error
            case .critical: return .fault
            }
        }
        
        static func < (lhs: LogLevel, rhs: LogLevel) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }
    
    // MARK: - Log Categories
    enum Category: String, CaseIterable, Codable {
        case authentication = "🔐 Auth"
        case scanning = "📸 Scan"
        case analysis = "🧠 Analysis"
        case networking = "🌐 Network"
        case database = "💾 Database"
        case ui = "🎨 UI"
        case notifications = "🔔 Notifications"
        case performance = "⚡️ Performance"
        case camera = "📷 Camera"
        case userAction = "👆 User"
        case lifecycle = "♻️ Lifecycle"
        case settings = "⚙️ Settings"
        case error = "🐛 Error"
        case api = "🔌 API"
        case analytics = "📊 Analytics"
        case security = "🔒 Security"
        
        var subsystem: String {
            "com.greenlens.app.\(rawValue.lowercased().filter { $0.isLetter })"
        }
    }

    // MARK: - Properties
    private let osLogger: Logger
    private let fileLogger: FileLogger
    private let analyticsLogger: AnalyticsLogger
    private var logBuffer: [LogEntry] = []
    private let bufferSize = 1000
    private let queue = DispatchQueue(label: "com.greenlens.logger", qos: .utility)
    
    // Configuration
    var minimumLogLevel: LogLevel = .debug {
        didSet {
            log(.info, category: .settings, "Minimum log level changed to \(minimumLogLevel)")
        }
    }
    
    var enableFileLogging = true
    var enableAnalytics = true
    var enableConsoleLogging = true
    
    // MARK: - Initialization
    private init() {
        self.osLogger = Logger(subsystem: "com.greenlens.app", category: "main")
        self.fileLogger = FileLogger()
        self.analyticsLogger = AnalyticsLogger()
        
        #if DEBUG
        minimumLogLevel = .verbose
        #else
        minimumLogLevel = .info
        #endif
        
        log(.info, category: .lifecycle, "Logger initialized")
    }
    
    // MARK: - Main Logging Methods
    
    /// Log a message with specified level and category
    func log(_ level: LogLevel,
             category: Category,
             _ message: String,
             file: String = #file,
             function: String = #function,
             line: Int = #line) {
        
        guard level >= minimumLogLevel else { return }
        
        let entry = LogEntry(
            level: level,
            category: category,
            message: message,
            file: file,
            function: function,
            line: line,
            timestamp: Date(),
            threadName: Thread.current.name ?? "Unknown"
        )
        
        queue.async { [weak self] in
            self?.processLogEntry(entry)
        }
    }
    
    /// Log with additional metadata
    func log(_ level: LogLevel,
             category: Category,
             _ message: String,
             metadata: [String: Any],
             file: String = #file,
             function: String = #function,
             line: Int = #line) {
        
        var enrichedMessage = message
        if !metadata.isEmpty {
            let metadataString = metadata.map { "\($0.key): \($0.value)" }.joined(separator: ", ")
            enrichedMessage += " | \(metadataString)"
        }
        
        log(level, category: category, enrichedMessage, file: file, function: function, line: line)
    }
    
    // MARK: - Convenience Methods
    
    func verbose(_ message: String, category: Category = .ui, file: String = #file, function: String = #function, line: Int = #line) {
        log(.verbose, category: category, message, file: file, function: function, line: line)
    }
    
    func debug(_ message: String, category: Category = .ui, file: String = #file, function: String = #function, line: Int = #line) {
        log(.debug, category: category, message, file: file, function: function, line: line)
    }
    
    func info(_ message: String, category: Category = .ui, file: String = #file, function: String = #function, line: Int = #line) {
        log(.info, category: category, message, file: file, function: function, line: line)
    }
    
    func warning(_ message: String, category: Category = .ui, file: String = #file, function: String = #function, line: Int = #line) {
        log(.warning, category: category, message, file: file, function: function, line: line)
    }
    
    func error(_ message: String, category: Category = .error, file: String = #file, function: String = #function, line: Int = #line) {
        log(.error, category: category, message, file: file, function: function, line: line)
    }
    
    func critical(_ message: String, category: Category = .error, file: String = #file, function: String = #function, line: Int = #line) {
        log(.critical, category: category, message, file: file, function: function, line: line)
    }
    
    // MARK: - Error Logging
    
    func logError(_ error: Error,
                  category: Category = .error,
                  context: String? = nil,
                  file: String = #file,
                  function: String = #function,
                  line: Int = #line) {
        
        var message = "Error occurred: \(error.localizedDescription)"
        if let context = context {
            message += " | Context: \(context)"
        }
        
        // Log technical details
        message += " | Type: \(type(of: error))"
        
        if let nsError = error as NSError? {
            message += " | Domain: \(nsError.domain), Code: \(nsError.code)"
            if !nsError.userInfo.isEmpty {
                message += " | UserInfo: \(nsError.userInfo)"
            }
        }
        
        log(.error, category: category, message, file: file, function: function, line: line)
    }
    
    // MARK: - Performance Logging
    
    func logPerformance(_ operationName: String,
                       duration: TimeInterval,
                       metadata: [String: Any] = [:],
                       file: String = #file,
                       function: String = #function,
                       line: Int = #line) {
        
        var metadataDict = metadata
        metadataDict["duration_ms"] = String(format: "%.2f", duration * 1000)
        metadataDict["operation"] = operationName
        
        let level: LogLevel = duration > 1.0 ? .warning : .info
        log(level, category: .performance, "Performance: \(operationName)", metadata: metadataDict, file: file, function: function, line: line)
    }
    
    // MARK: - Network Logging
    
    func logNetworkRequest(_ request: URLRequest,
                          file: String = #file,
                          function: String = #function,
                          line: Int = #line) {
        
        var metadata: [String: Any] = [:]
        metadata["url"] = request.url?.absoluteString ?? "unknown"
        metadata["method"] = request.httpMethod ?? "GET"
        if let headers = request.allHTTPHeaderFields {
            metadata["headers"] = headers
        }
        
        log(.debug, category: .networking, "Network request", metadata: metadata, file: file, function: function, line: line)
    }
    
    func logNetworkResponse(_ response: URLResponse?,
                           data: Data?,
                           error: Error?,
                           file: String = #file,
                           function: String = #function,
                           line: Int = #line) {
        
        var metadata: [String: Any] = [:]
        
        if let httpResponse = response as? HTTPURLResponse {
            metadata["status_code"] = httpResponse.statusCode
            metadata["url"] = httpResponse.url?.absoluteString ?? "unknown"
        }
        
        if let data = data {
            metadata["response_size"] = data.count
        }
        
        let level: LogLevel = error != nil ? .error : .info
        let message = error != nil ? "Network request failed" : "Network request succeeded"
        
        if let error = error {
            metadata["error"] = error.localizedDescription
        }
        
        log(level, category: .networking, message, metadata: metadata, file: file, function: function, line: line)
    }
    
    // MARK: - User Action Logging
    
    func logUserAction(_ action: String,
                      screen: String,
                      metadata: [String: Any] = [:],
                      file: String = #file,
                      function: String = #function,
                      line: Int = #line) {
        
        var enrichedMetadata = metadata
        enrichedMetadata["action"] = action
        enrichedMetadata["screen"] = screen
        
        log(.info, category: .userAction, "User action: \(action) on \(screen)", metadata: enrichedMetadata, file: file, function: function, line: line)
    }
    
    // MARK: - Processing
    
    private func processLogEntry(_ entry: LogEntry) {
        // Add to buffer
        logBuffer.append(entry)
        if logBuffer.count > bufferSize {
            logBuffer.removeFirst()
        }
        
        // Console logging
        if enableConsoleLogging {
            logToConsole(entry)
        }
        
        // OS Log
        logToOSLog(entry)
        
        // File logging
        if enableFileLogging {
            fileLogger.write(entry)
        }
        
        // Analytics
        if enableAnalytics && entry.level >= .warning {
            analyticsLogger.track(entry)
        }
    }
    
    private func logToConsole(_ entry: LogEntry) {
        let timestamp = DateFormatter.logFormatter.string(from: entry.timestamp)
        let fileName = (entry.file as NSString).lastPathComponent
        
        print("""
        \(entry.level.emoji) [\(timestamp)] \(entry.category.rawValue)
        \(entry.message)
        📍 \(fileName):\(entry.line) \(entry.function)
        🧵 \(entry.threadName)
        ---
        """)
    }
    
    private func logToOSLog(_ entry: LogEntry) {
        let categoryLogger = Logger(subsystem: "com.greenlens.app", category: entry.category.rawValue)
        let message = "\(entry.message) [\(entry.file):\(entry.line)]"
        
        categoryLogger.log(level: entry.level.osLogType, "\(message)")
    }
    
    // MARK: - Retrieval & Export
    
    func getRecentLogs(count: Int = 100) -> [LogEntry] {
        queue.sync {
            Array(logBuffer.suffix(count))
        }
    }
    
    func getLogs(level: LogLevel? = nil, category: Category? = nil, limit: Int = 500) -> [LogEntry] {
        queue.sync {
            var filtered = logBuffer
            
            if let level = level {
                filtered = filtered.filter { $0.level >= level }
            }
            
            if let category = category {
                filtered = filtered.filter { $0.category == category }
            }
            
            return Array(filtered.suffix(limit))
        }
    }
    
    func exportLogs() -> String {
        queue.sync {
            logBuffer.map { $0.formatted() }.joined(separator: "\n")
        }
    }
    
    func clearLogs() {
        queue.async { [weak self] in
            self?.logBuffer.removeAll()
            self?.fileLogger.clearLogs()
            self?.log(.info, category: .lifecycle, "Logs cleared")
        }
    }
    
    // MARK: - Crash Reporting Integration
    
    func logCrash(_ exception: NSException) {
        let metadata: [String: Any] = [
            "name": exception.name.rawValue,
            "reason": exception.reason ?? "Unknown",
            "callStack": exception.callStackSymbols
        ]
        
        log(.critical, category: .error, "App crashed", metadata: metadata)
    }
}

// MARK: - Log Entry

struct LogEntry: Identifiable, Codable {
    var id = UUID()
    let level: GreenLensLogger.LogLevel
    let category: GreenLensLogger.Category
    let message: String
    let file: String
    let function: String
    let line: Int
    let timestamp: Date
    let threadName: String
    
    func formatted() -> String {
        let timestamp = DateFormatter.logFormatter.string(from: timestamp)
        let fileName = (file as NSString).lastPathComponent
        return "\(level.emoji) [\(timestamp)] \(category.rawValue) - \(message) [\(fileName):\(line)] {\(function)} on \(threadName)"
    }
}

// MARK: - File Logger

class FileLogger {
    private let fileManager = FileManager.default
    private let logDirectory: URL
    private let maxFileSize: Int = 5_000_000 // 5MB
    private let maxFiles = 5
    
    init() {
        let documentsPath = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        logDirectory = documentsPath.appendingPathComponent("Logs", isDirectory: true)
        
        try? fileManager.createDirectory(at: logDirectory, withIntermediateDirectories: true)
    }
    
    func write(_ entry: LogEntry) {
        let logFile = currentLogFile()
        
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self = self else { return }
            
            let logString = entry.formatted() + "\n"
            
            if let data = logString.data(using: .utf8) {
                if self.fileManager.fileExists(atPath: logFile.path) {
                    if let fileHandle = try? FileHandle(forWritingTo: logFile) {
                        fileHandle.seekToEndOfFile()
                        fileHandle.write(data)
                        try? fileHandle.close()
                    }
                } else {
                    try? data.write(to: logFile)
                }
            }
            
            self.rotateLogsIfNeeded()
        }
    }
    
    private func currentLogFile() -> URL {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let filename = "greenlens-\(formatter.string(from: Date())).log"
        return logDirectory.appendingPathComponent(filename)
    }
    
    private func rotateLogsIfNeeded() {
        guard let attributes = try? fileManager.attributesOfItem(atPath: currentLogFile().path),
              let fileSize = attributes[.size] as? Int,
              fileSize > maxFileSize else {
            return
        }
        
        // Get all log files
        guard let files = try? fileManager.contentsOfDirectory(at: logDirectory, includingPropertiesForKeys: [.creationDateKey]) else {
            return
        }
        
        // Sort by creation date
        let sortedFiles = files.sorted { file1, file2 in
            guard let date1 = try? file1.resourceValues(forKeys: [.creationDateKey]).creationDate,
                  let date2 = try? file2.resourceValues(forKeys: [.creationDateKey]).creationDate else {
                return false
            }
            return date1 > date2
        }
        
        // Remove old files
        if sortedFiles.count > maxFiles {
            sortedFiles.dropFirst(maxFiles).forEach { file in
                try? fileManager.removeItem(at: file)
            }
        }
    }
    
    func clearLogs() {
        try? fileManager.removeItem(at: logDirectory)
        try? fileManager.createDirectory(at: logDirectory, withIntermediateDirectories: true)
    }
    
    func getAllLogFiles() -> [URL] {
        (try? fileManager.contentsOfDirectory(at: logDirectory, includingPropertiesForKeys: nil)) ?? []
    }
}

// MARK: - Analytics Logger

class AnalyticsLogger {
    
    func track(_ entry: LogEntry) {
        // Integration point for analytics services
        // Examples: Firebase, Mixpanel, Amplitude
        
        #if DEBUG
        print("📊 Analytics: \(entry.category.rawValue) - \(entry.message)")
        #endif
        
        // TODO: Implement actual analytics tracking
        // Firebase.Analytics.logEvent(...)
        // Mixpanel.track(...)
    }
}

// MARK: - Performance Measurement

class PerformanceLogger {
    private let logger = GreenLensLogger.shared
    private var startTime: Date
    private let operationName: String
    private let metadata: [String: Any]
    
    init(_ operationName: String, metadata: [String: Any] = [:]) {
        self.operationName = operationName
        self.metadata = metadata
        self.startTime = Date()
        logger.verbose("Started: \(operationName)", category: .performance)
    }
    
    func complete(additionalMetadata: [String: Any] = [:]) {
        let duration = Date().timeIntervalSince(startTime)
        var allMetadata = metadata
        allMetadata.merge(additionalMetadata) { $1 }
        logger.logPerformance(operationName, duration: duration, metadata: allMetadata)
    }
    
    deinit {
        complete()
    }
}

// MARK: - Date Formatter Extension

extension DateFormatter {
    static let logFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return formatter
    }()
}

// MARK: - SwiftUI Log Viewer

struct LogViewerView: View {
    @StateObject private var viewModel = LogViewerViewModel()
    @State private var selectedLevel: GreenLensLogger.LogLevel?
    @State private var selectedCategory: GreenLensLogger.Category?
    @State private var searchText = ""
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Filters
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        FilterChip(title: "All Levels", isSelected: selectedLevel == nil) {
                            selectedLevel = nil
                            viewModel.filterLogs(level: nil, category: selectedCategory)
                        }
                        
                        ForEach(GreenLensLogger.LogLevel.allCases, id: \.self) { level in
                            FilterChip(
                                title: "\(level.emoji) \(String(describing: level).capitalized)",
                                isSelected: selectedLevel == level
                            ) {
                                selectedLevel = level
                                viewModel.filterLogs(level: level, category: selectedCategory)
                            }
                        }
                    }
                    .padding(.horizontal)
                }
                .padding(.vertical, 8)
                
                Divider()
                
                // Logs List
                List(viewModel.filteredLogs) { log in
                    LogEntryRow(entry: log)
                }
                .listStyle(.plain)
            }
            .navigationTitle("Log Viewer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Export Logs") {
                            viewModel.exportLogs()
                        }
                        
                        Button("Clear Logs", role: .destructive) {
                            viewModel.clearLogs()
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .searchable(text: $searchText, prompt: "Search logs...")
            .onChange(of: searchText) { _, newValue in
                viewModel.searchLogs(query: newValue)
            }
        }
    }
}

struct FilterChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isSelected ? .white : .primary)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background {
                    Capsule()
                        .fill(isSelected ? Color.accentGreen : Color.gray.opacity(0.2))
                }
        }
    }
}

struct LogEntryRow: View {
    let entry: LogEntry
    @State private var isExpanded = false
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(entry.level.emoji)
                    .font(.system(size: 16))
                
                Text(entry.category.rawValue)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                
                Spacer()
                
                Text(entry.timestamp, style: .time)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
            
            Text(entry.message)
                .font(.system(size: 14))
                .lineLimit(isExpanded ? nil : 2)
            
            if isExpanded {
                VStack(alignment: .leading, spacing: 4) {
                    Text("📍 \((entry.file as NSString).lastPathComponent):\(entry.line)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                    
                    Text("🧵 \(entry.threadName)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 4)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.spring(response: 0.3)) {
                isExpanded.toggle()
            }
        }
    }
}

class LogViewerViewModel: ObservableObject {
    @Published var filteredLogs: [LogEntry] = []
    private let logger = GreenLensLogger.shared
    private var allLogs: [LogEntry] = []
    
    init() {
        refreshLogs()
    }
    
    func refreshLogs() {
        allLogs = logger.getRecentLogs(count: 500)
        filteredLogs = allLogs
    }
    
    func filterLogs(level: GreenLensLogger.LogLevel?, category: GreenLensLogger.Category?) {
        filteredLogs = logger.getLogs(level: level, category: category)
    }
    
    func searchLogs(query: String) {
        if query.isEmpty {
            filteredLogs = allLogs
        } else {
            filteredLogs = allLogs.filter { log in
                log.message.localizedCaseInsensitiveContains(query) ||
                log.category.rawValue.localizedCaseInsensitiveContains(query)
            }
        }
    }
    
    func exportLogs() {
        let logs = logger.exportLogs()
        // TODO: Implement share sheet for exporting
        print("Exporting logs: \(logs.count) characters")
    }
    
    func clearLogs() {
        logger.clearLogs()
        refreshLogs()
    }
}


