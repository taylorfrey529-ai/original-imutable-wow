cmake_minimum_required(VERSION 3.16)
project(agents_of_chatgpt_wow_server VERSION 0.1.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

add_executable(agent-realm
    src/server.cpp
)

target_compile_options(agent-realm PRIVATE
    -Wall -Wextra -Wpedantic -Wconversion -Wshadow
)

if (UNIX)
    target_link_libraries(agent-realm PRIVATE pthread)
endif()

install(TARGETS agent-realm RUNTIME DESTINATION bin)
install(FILES config/agent-realm.conf DESTINATION share/agents-of-chatgpt-wow-server)

enable_testing()
add_test(
    NAME protocol_smoke
    COMMAND python3 ${CMAKE_CURRENT_SOURCE_DIR}/tests/smoke_test.py
        --server $<TARGET_FILE:agent-realm>
)
