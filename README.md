# Canteen Pre-Order App

A Flutter Android app that lets students pre-order food from the school canteen and lets canteen staff manage the orders live, backed by Cloud Firestore.

**Project Code:** Capstone Project X5 · **Workstation:** #25

## Project Overview

**Problem.** During breaks the canteen line is long. Students lose most of their break queueing and waiting while their food is prepared, and staff get a rush of orders all at once.

**Intended users.**
- **Students**, who browse the menu, order ahead and pick up when the food is ready.
- **Canteen staff**, who see incoming orders in a live queue, prepare them and mark them ready.

**Purpose.** Students order ahead from their phone and come to the counter only when their order is **Ready**. Staff get a clear queue in the order the orders came in, instead of shouted orders at the counter.

**Scope.** As agreed for this capstone, the app is cash-on-pickup only, serves a single canteen and has no user accounts (students type their student ID).

## Project Objectives

1. Show the canteen menu live, grouped by category, with sold-out items marked.
2. Let a student build a cart and place a pre-order that gets a unique pickup number.
3. Show the order status live (Pending → Ready → Picked up) without refreshing.
4. Give staff a PIN-protected mode to manage the order queue and the menu.
5. Keep order history accurate even when menu prices change later.
6. Apply object-oriented design: models, a service layer, and state objects that can be tested without Firebase.

## Student Information

| | |
|---|---|
| **Full Name** | Rey Galo |
| **Course** | BS Information Technology (BSIT) |
| **Year and Section** | 3rd Year, Section G1 |
| **Subject** | CSIT284 – Mobile Development |

## Features

**Student (default mode)**
- Live menu grouped by category, with sold-out items greyed out
- Food details screen with photo and description
- Bottom navigation: Menu, Orders, Cart (with item count badge)
- Cart with quantity steppers and a running total
- Checkout with student ID and name (remembered on the phone), cash on pickup
- Order status screen with a pickup number (e.g. `#0042`) and a live Pending → Ready → Picked up status
- Cancel an order while it is still Pending
- My Orders: order history for the saved student ID
- If the menu changes during checkout (price change or sold out), the cart is updated and the student is told before the order goes through

**Staff (tap the avatar → Staff Mode, or long-press "School Canteen" in the menu header, then enter the PIN)**
- Live order queue with Pending and Ready tabs, counts, and how long each order has waited
- **Mark Ready**, **Picked up**, **Cancel** a pending order, or mark a ready order as a **no-show**
- Menu management: add, edit or delete items and toggle sold-out
- "Load sample menu" to fill an empty menu

**Validation and error handling**
- Required fields, price check and photo-link check on the menu item form
- Student ID and name required at checkout
- "Wrong PIN" message on the staff PIN screen
- Status changes are checked in a transaction, so two staff phones can't change the same order twice
- Empty, loading and error states on the lists

## Technologies Used

| Area | Technology |
|---|---|
| Language | Dart |
| Framework | Flutter (Material 3), Android target |
| Database | Cloud Firestore (Firebase) |
| State management | `provider` (`ChangeNotifier`, `Provider`) |
| Local storage | `shared_preferences` (saved student ID and name) |
| Formatting | `intl` (peso prices, dates) |
| Testing | `flutter_test`, `fake_cloud_firestore` (in-memory Firestore) |
| Tools | VS Code / Android Studio, Firebase CLI, FlutterFire CLI, Git, GitHub |
| CI | GitHub Actions: runs the tests and builds a release APK on every push to `main` |

## Software Design

### Architecture

The app uses a **layered architecture**. Each layer only talks to the layers below it.

```mermaid
flowchart TD
    UI["Presentation layer<br/>screens/ and widgets/"]
    State["State layer<br/>CartProvider, StudentProvider"]
    Services["Service layer<br/>MenuService, OrderService, ConfigService"]
    Models["Domain models<br/>FoodItem, CartItem, CanteenOrder, OrderLine, OrderStatus"]
    DB[("Cloud Firestore<br/>menu_items, orders, config")]
    Prefs[("shared_preferences")]

    UI --> State
    UI --> Services
    State --> Models
    State --> Prefs
    Services --> Models
    Services --> DB
```

| Folder | Responsibility |
|---|---|
| `lib/models/` | Plain data classes and their conversion to and from Firestore maps |
| `lib/services/` | **All** Firestore access (queries, transactions, writes) |
| `lib/state/` | App state that the UI listens to (cart, saved student) |
| `lib/screens/student/`, `lib/screens/staff/` | The screens for each mode |
| `lib/widgets/` | Reusable UI pieces (menu card, quantity stepper, status chip, cart bar) |
| `lib/theme/` | Colors, spacing and text styles in one place |

This is close to **MVVM**: models hold data, the providers and services act as view-models, and screens only display data and forward taps.

### Class Diagram

```mermaid
classDiagram
    class FoodItem {
        +String id
        +String name
        +double price
        +String category
        +String? imageUrl
        +String? description
        +bool available
        +fromMap(id, map) FoodItem
        +toMap() Map
    }
    class CartItem {
        +FoodItem item
        +int qty
        +double subtotal
        +toOrderLine() OrderLine
    }
    class OrderLine {
        +String menuItemId
        +String name
        +double price
        +int qty
        +double subtotal
    }
    class OrderStatus {
        <<enumeration>>
        pending
        ready
        picked_up
        cancelled
    }
    class CanteenOrder {
        +String id
        +int orderNo
        +String studentId
        +String studentName
        +List~OrderLine~ items
        +double total
        +OrderStatus status
        +DateTime? createdAt
        +fromMap(id, map) CanteenOrder
    }
    class CartProvider {
        -Map~String, CartItem~ _items
        +add(FoodItem)
        +decrement(itemId)
        +remove(itemId)
        +syncWithMenu(fresh)
        +clear()
        +double total
    }
    class StudentProvider {
        +String? studentId
        +String? studentName
        +load()
        +save(id, name)
    }
    class MenuService {
        -FirebaseFirestore _db
        +watchMenu() Stream
        +addItem(FoodItem)
        +updateItem(FoodItem)
        +setAvailable(id, bool)
        +deleteItem(id)
    }
    class OrderService {
        -FirebaseFirestore _db
        +placeOrder(...) Future~String~
        +watchOrder(id) Stream
        +watchStudentOrders(studentId) Stream
        +watchOrdersByStatus(status) Stream
        +markReady(id)
        +markPickedUp(id)
        +cancelOrder(id)
        +markNoShow(id)
        -_changeStatus(...)
    }
    class ConfigService {
        -FirebaseFirestore _db
        +verifyStaffPin(pin) Future~bool~
    }

    CartProvider "1" o-- "*" CartItem
    CartItem --> FoodItem
    CartItem ..> OrderLine : creates
    CanteenOrder "1" *-- "1..*" OrderLine
    CanteenOrder --> OrderStatus
    MenuService ..> FoodItem
    OrderService ..> CanteenOrder
```

### Order Lifecycle

```mermaid
stateDiagram-v2
    [*] --> pending : student places order
    pending --> ready : staff Mark Ready
    pending --> cancelled : student or staff cancels
    ready --> picked_up : staff Picked up
    ready --> cancelled : staff no-show
    picked_up --> [*]
    cancelled --> [*]
```

### Object-Oriented Principles Applied

- **Encapsulation.** `CartProvider` keeps its items in a private map and only exposes a read-only list plus methods like `add` and `decrement`, so the cart can't be put into an invalid state. Each service keeps its `FirebaseFirestore` instance private.
- **Abstraction.** Screens call `orderService.markReady(id)` without knowing about Firestore documents or transactions. All status changes go through one private method, `_changeStatus`, which checks the current status first.
- **Inheritance.** `CartProvider` and `StudentProvider` extend Flutter's `ChangeNotifier`, and every screen extends `StatelessWidget` or `StatefulWidget`.
- **Polymorphism.** Every screen and widget overrides `build()`, and Flutter calls it the same way for all of them. `MenuChangedException` implements Dart's `Exception` interface and overrides `toString()`.
- **Single responsibility.** Models hold data, services hold database logic, providers hold UI state, and screens only display.

### Design Patterns

- **Dependency Injection.** `CanteenApp` receives the `FirebaseFirestore` instance and passes it to each service through the constructor. Tests pass a fake in-memory Firestore instead, so they run without the internet.
- **Observer (Provider + Streams).** `ChangeNotifier` providers notify the screens when the cart changes, and Firestore `Stream`s push live order and menu updates to the screens.
- **Service layer.** Only `lib/services/` touches the database, so screens never build queries.
- **Factory constructors.** `FoodItem.fromMap` and `CanteenOrder.fromMap` build objects from Firestore data.
- **State machine.** The order status can only follow the transitions in the diagram above, enforced both in `OrderService` and in `firestore.rules`.

### Database Design (Firestore)

| Collection | Fields |
|---|---|
| `menu_items` | name, price, category, imageUrl?, description?, available, createdAt |
| `orders` | orderNo, studentId, studentName, items[{menuItemId, name, price, qty}], total, status (`pending`/`ready`/`picked_up`/`cancelled`), paymentMethod, createdAt, readyAt, closedAt |
| `config/app` | staffPin, nextOrderNo |

Order lines copy the item's name and price, so editing the menu later doesn't change past orders. Pickup numbers come from `config/app.nextOrderNo`, which is read and increased inside a transaction so two students never get the same number.

## Installation and Setup

**Requirements:** Flutter SDK (stable), VS Code or Android Studio, an Android phone or emulator. On Windows, turn on **Developer Mode** (`start ms-settings:developers`), which plugin builds need.

1. Clone the repository and open the app folder:
   ```sh
   git clone https://github.com/Rey-Galo/CSIT284-Capstone-Galo.git
   cd CSIT284-Capstone-Galo/capstone_galo
   ```
2. Install the dependencies:
   ```sh
   flutter pub get
   ```
3. Run the app on a connected phone or emulator:
   ```sh
   flutter run
   ```
   The app is already connected to the Firebase project `canteen-preorder-6fab0` (`lib/firebase_options.dart` and `android/app/google-services.json` hold public client settings, not secrets).
4. Open Staff Mode (PIN **1234**) → Menu, and tap **Load sample menu** if the menu is empty.
5. Run the tests (no Firebase needed):
   ```sh
   flutter test
   ```

**Using your own Firebase project (optional)**
```sh
npm install -g firebase-tools
firebase login
dart pub global activate flutterfire_cli
flutterfire configure --platforms=android,web
firebase deploy --only firestore:rules
```
To change the staff PIN, create the document `config/app` with a string field `staffPin`.

**Download the APK.** Every push to `main` builds a release APK in GitHub Actions: open the **Actions** tab → latest **Build APK** run → **Artifacts**.

**Demo mode.** On a platform without Firebase settings (for example Windows desktop), the app starts with an in-memory database filled with the sample menu and shows a **DEMO DATA** banner. The data resets when the app restarts.

## Screenshots

| Menu | Food details | Cart |
|---|---|---|
| ![Menu](docs/screenshots/menu.png) | ![Food details](docs/screenshots/food_details.png) | ![Cart](docs/screenshots/cart.png) |

| Order status | My Orders | Staff PIN |
|---|---|---|
| ![Order status](docs/screenshots/order_status.png) | ![My Orders](docs/screenshots/my_orders.png) | ![Staff PIN](docs/screenshots/staff_pin.png) |

| Staff order queue | Menu management | Add / edit item |
|---|---|---|
| ![Staff orders](docs/screenshots/staff_orders.png) | ![Menu management](docs/screenshots/menu_manage.png) | ![Item form](docs/screenshots/item_form.png) |

## Known Limitations

- **No user accounts.** Anyone who types a student ID can see that ID's orders.
- **Staff PIN is checked in the app.** It keeps students out of staff mode in normal use, but it is not real security. The Firestore rules can only check that each write has the right shape and follows the allowed status changes.
- **Cash on pickup only.** No online payment.
- **Single canteen.** No support for several canteens or stalls.
- **Menu photos are links.** Uploading photos would need Firebase Storage, which requires the paid Blaze plan, so items take an image URL instead.
- **No push notifications.** The status updates live only while the app is open.
- **Android only.** iOS was not set up or tested.

## Future Improvements

- Student and staff login with Firebase Authentication, with role-based security rules
- Push notifications (Firebase Cloud Messaging) when an order becomes Ready
- Online payment (GCash / Maya)
- Photo upload with Firebase Storage
- Estimated preparation time, and ordering ahead for a specific break
- Sales reports for staff (best sellers, daily totals)
- Support for several canteens or stalls
